"""Build a7c-autoexec.so from the camera's own libAK8975.so.

The patched copy gets the ARM hook at .text start and a DT_INIT entry that
points at it, so a preloaded copy runs the hook as its constructor.  The
original /usr/lib/libAK8975.so is never touched: only this copy is installed.

Usage:
    python build_autoexec_a7c.py <libAK8975.so> <out.so> [--marker]
"""
from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path

from keystone import Ks, KS_ARCH_ARM, KS_MODE_ARM

LOCK_PATH = "/tmp_bt/ae.lock"
TMP_BT_DIR = "/tmp_bt"
TMPFS_TYPE = "tmpfs"
TMPFS_OPTS = "size=2048k"
AUTOEXEC_SH = "/tmp/autoexec.sh"
MARKER_PATH = "/tmp/a7c-hook.log"

# --- hook body -------------------------------------------------------------
# r0..r3 and r12 are caller-saved; the constructor may be entered by any
# process, so everything used is saved.  No libc calls: raw syscalls only,
# which keeps the stub independent of the host library's PLT.
HOOK_HEAD = """
    push {r4, r5, r6, r7, lr}
    sub sp, sp, #80
    adr r0, str_mnt_disable_hook
    mov r1, #0
    mov r7, #33
    svc #0
    cmp r0, #0
    beq exit_clean
    adr r0, str_mnt_disable_txt
    mov r1, #0
    mov r7, #33
    svc #0
    cmp r0, #0
    beq exit_clean
    adr r0, str_tmp_disable_hook
    mov r1, #0
    mov r7, #33
    svc #0
    cmp r0, #0
    beq exit_clean
    adr r0, str_autoexec_sh
    mov r1, #0
    mov r7, #33
    svc #0
    cmp r0, #0
    bne exit_clean
"""

HOOK_MARKER = """
    @ diagnostic marker: proves the constructor actually ran
    adr r0, str_marker
    movw r1, #1089
    movw r2, #420
    mov r7, #5
    svc #0
    cmp r0, #0
    blt marker_done
    mov r4, r0
    adr r1, str_marker_msg
    mov r2, #MARKER_LEN
    mov r7, #4
    svc #0
    mov r0, r4
    mov r7, #6
    svc #0
marker_done:
"""

HOOK_TAIL = """
    adr r0, str_autoexec_lock
    mov r1, #193
    movw r2, #420
    mov r7, #5
    svc #0
    cmp r0, #0
    bge lock_acquired
    cmn r0, #17
    beq exit_clean
    @ /tmp_bt can still be a read-only rootfs when Bluetooth is off: mount and retry.
    adr r0, str_tmpfs
    adr r1, str_tmp_bt
    adr r2, str_tmpfs
    mov r3, #0
    adr r4, str_tmpfs_opts
    mov r7, #21
    svc #0
    adr r0, str_autoexec_lock
    mov r1, #193
    movw r2, #420
    mov r7, #5
    svc #0
    cmp r0, #0
    bge lock_acquired
    cmn r0, #17
    beq exit_clean
    @ one-line diagnostic when even the lock cannot be created
    adr r0, str_hook_err
    movw r1, #577
    movw r2, #420
    mov r7, #5
    svc #0
    cmp r0, #0
    blt exit_clean
    mov r4, r0
    adr r1, str_hook_err_msg
    mov r2, #LEN_ERR
    mov r7, #4
    svc #0
    mov r0, r4
    mov r7, #6
    svc #0
    b exit_clean
lock_acquired:
    mov r7, #6
    svc #0
    @ double fork: the constructor returns at once, the grandchild owns the shell
    mov r7, #2
    svc #0
    cmp r0, #0
    bne exit_clean
    mov r7, #2
    svc #0
    cmp r0, #0
    beq in_grandchild
    mov r0, #0
    mov r7, #1
    svc #0
in_grandchild:
    mov r7, #66
    svc #0
    adr r0, str_bin_sh
    adr r1, str_autoexec_sh
    mov r2, #0
    str r0, [sp, #0]
    str r1, [sp, #4]
    str r2, [sp, #8]
    adr r3, str_env_path
    str r3, [sp, #16]
    str r2, [sp, #20]
    adr r0, str_bin_sh
    mov r1, sp
    add r2, sp, #16
    mov r7, #11
    svc #0
    mov r0, #1
    mov r7, #1
    svc #0
exit_clean:
    add sp, sp, #80
    pop {r4, r5, r6, r7, pc}
"""

ERR_MSG = "HOOK_FAIL ae.lock\n"
MARKER_MSG = "A7C_HOOK_RAN\n"


def build_code(with_marker: bool) -> bytes:
    # The marker goes first so a run can be observed even when a killswitch
    # file makes the hook return before doing any real work.
    body = HOOK_MARKER if with_marker else ""
    body += HOOK_HEAD
    body += HOOK_TAIL
    body = body.replace("#MARKER_LEN", str(len(MARKER_MSG.encode())))
    body = body.replace("#LEN_ERR", str(len(ERR_MSG.encode())))
    strings = [
        ('str_mnt_disable_hook', '/mnt/disable_hook'),
        ('str_mnt_disable_txt', '/mnt/disable.txt'),
        ('str_tmp_disable_hook', '/tmp/disable_hook'),
        ('str_autoexec_sh', AUTOEXEC_SH),
        ('str_autoexec_lock', LOCK_PATH),
        ('str_bin_sh', '/bin/sh'),
        ('str_env_path', 'PATH=/usr/bin:/bin:/sbin:/usr/sbin:/tmp'),
        ('str_tmpfs', TMPFS_TYPE),
        ('str_tmp_bt', TMP_BT_DIR),
        ('str_tmpfs_opts', TMPFS_OPTS),
        ('str_hook_err', '/tmp/a7c-hook-err.log'),
        ('str_hook_err_msg', ERR_MSG.replace("\n", "\\n")),
        ('str_marker', MARKER_PATH),
        ('str_marker_msg', MARKER_MSG.replace("\n", "\\n")),
    ]
    text = body + "\n".join('%s:\n    .asciz "%s"\n    .align 2' % (n, v) for n, v in strings)
    ks = Ks(KS_ARCH_ARM, KS_MODE_ARM)
    encoding, _ = ks.asm(text)
    return bytes(encoding)


def u32(b: bytes, off: int) -> int:
    return struct.unpack_from("<I", b, off)[0]


def patch(src: bytes, code: bytes) -> bytes:
    so = bytearray(src)
    if so[:4] != b"\x7fELF":
        raise ValueError("not an ELF file")
    e_shoff = u32(so, 0x20)
    e_shentsize = struct.unpack_from("<H", so, 0x2E)[0]
    e_shnum = struct.unpack_from("<H", so, 0x30)[0]
    e_shstrndx = struct.unpack_from("<H", so, 0x32)[0]
    shstr_off = u32(so, e_shoff + e_shstrndx * e_shentsize + 0x10)
    text_addr = text_off = text_size = rodata_off = None
    dyn_off = dyn_size = None
    for i in range(e_shnum):
        sh = e_shoff + i * e_shentsize
        name_off = u32(so, sh)
        name_end = so.index(b"\x00", shstr_off + name_off)
        name = so[shstr_off + name_off:name_end].decode("ascii", "replace")
        sh_type = u32(so, sh + 4)
        sh_addr = u32(so, sh + 0xC)
        sh_offset = u32(so, sh + 0x10)
        sh_size = u32(so, sh + 0x14)
        if name == ".text":
            text_addr, text_off, text_size = sh_addr, sh_offset, sh_size
        elif name == ".rodata":
            rodata_off = sh_offset
        if sh_type == 6:
            dyn_off, dyn_size = sh_offset, sh_size
    if None in (text_addr, text_off, text_size) or dyn_off is None:
        raise ValueError("missing .text/.dynamic")
    if (text_off & 3) or (text_addr & 3):
        raise ValueError(".text not 4-byte aligned")
    if rodata_off is not None and text_off < rodata_off and text_off + len(code) >= rodata_off:
        raise ValueError("hook would overrun into .rodata")
    if len(code) > text_size:
        raise ValueError("hook larger than .text")
    so[text_off:text_off + len(code)] = code

    off = dyn_off
    null_off = None
    while off < dyn_off + dyn_size:
        tag = u32(so, off)
        if tag == 12:
            raise ValueError("host already defines DT_INIT")
        if tag == 0:
            null_off = off
            break
        off += 8
    if null_off is None or null_off + 16 > dyn_off + dyn_size:
        raise ValueError("no free DT_NULL slot")
    if so[null_off + 8:null_off + 16] != b"\x00" * 8:
        raise ValueError("slot after DT_NULL is not zero")
    struct.pack_into("<II", so, null_off, 12, text_addr)
    struct.pack_into("<II", so, null_off + 8, 0, 0)
    return bytes(so)


def main() -> int:
    src = Path(sys.argv[1])
    out = Path(sys.argv[2])
    with_marker = "--marker" in sys.argv[3:]
    code = build_code(with_marker)
    patched = patch(src.read_bytes(), code)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(patched)
    print("stub bytes:", len(code))
    print("stub sha256:", hashlib.sha256(code).hexdigest())
    print("so bytes:", len(patched))
    print("so sha256:", hashlib.sha256(patched).hexdigest())
    print("written:", out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
