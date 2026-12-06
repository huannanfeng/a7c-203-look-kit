#!/bin/sh
# v11i (2026-12-05)  = v11h 的部署结果完全不变，只加"减风险/可自救"的保险。
#   判据部分(时间差/同PID/maps/hook字/单次锁)与 v11h 逐字一致，未改。
#
#   1) ko 熔断   : insmod 之前写 ko_try.flag，模块确认加载后立即删除。
#                  下次开机若 flag 还在 -> 说明上次死在 insmod -> 本次跳过整条滤镜链
#                  (等同实机验证过的 B 组状态: 菜单正常、只是不变色)，并累计失败次数，
#                  连续 3 次才写 ko_blocked.flag 永久停用。删掉该文件即恢复尝试。
#   2) UI 熔断   : 打内存补丁之前写 ui_try.flag，补丁后 im.elf 仍活着才删除。
#                  im.elf 被补丁打崩 -> 下次开机跳过补丁(用原厂库)，同样连续 3 次才永久停用。
#   3) 完整性校验 : ko / UI库 / payload / hook4 按已知字节数比对，被截断就退回原厂库或跳过，
#                  绝不带着半截文件去 insmod 或 dd。
#   4) 日志封顶   : deploy-history.log 超 64KB 自动清空，防止长期增长。
#   5) preload体检: /etc/ld.so.preload 不是预期 21 字节时记一条，并把原件备份到 /setting。
#
# v11j (2026-12-05) 修 3 处，部署结果与 v11i 完全一致，仅在出错时才走新分支：
#   6) 执行位自愈 : zvc_all_sel1.elf 必须是 40960 字节且可执行。若被上传工具改回 644
#                  (2026-12-05 颜色全掉的真因)，当场 chmod 755 再执行，并记一条 exec_fix。
#                  尺寸不对则整条滤镜链跳过，绝不执行半截文件。
#   7) 日志封顶   : /tmp_bt 下的 LOG 同样按 64KB 封顶(该分区很小，长期挂机会写满)。
#   8) 触摸日志封顶: /setting/zvc/look-touch.log 超 256KB 先清空再取基线，
#                  否则 im.elf 每次触摸都追加，长期会吃满 20MB 的 /setting。
BB=/bin/busybox
LOG=/tmp_bt/a7c-boot-deploy.log
H=/setting/zvc/deploy-history.log
G=/setting/zvc

# 7) LOG 封顶 (v11j)
LSZ=$($BB wc -c < $LOG 2>/dev/null)
[ -n "$LSZ" ] && [ "$LSZ" -gt 65536 ] && : > $LOG

# 4) 日志封顶
SZ=$($BB wc -c < $H 2>/dev/null)
[ -n "$SZ" ] && [ "$SZ" -gt 65536 ] && : > $H

U=$($BB cat /proc/uptime)
U=${U%%.*}
echo "enter u=$U" >> $H 2>/dev/null

# 5) preload 体检(只读，不改内容)
PS=$($BB wc -c < /etc/ld.so.preload 2>/dev/null)
[ "$PS" != "21" ] && echo "warn_preload_sz=$PS u=$U" >> $H 2>/dev/null
[ -f $G/ld.so.preload.bak ] || $BB cp -f /etc/ld.so.preload $G/ld.so.preload.bak 2>/dev/null

# im.elf 还没起来就等，最多 25 秒
PID=""
n=0
while [ $n -lt 25 ]; do
  PID=$($BB pidof im.elf 2>/dev/null)
  [ -n "$PID" ] && break
  $BB sleep 1
  n=$((n+1))
done
if [ -z "$PID" ]; then
  echo "exit_noim u=$U" >> $H 2>/dev/null
  exit 0
fi

U0=""
P0=""
if [ -f /tmp/.a7c_last_u ] && [ -f /tmp/.a7c_last_p ]; then
  U0=$($BB cat /tmp/.a7c_last_u 2>/dev/null)
  P0=$($BB cat /tmp/.a7c_last_p 2>/dev/null)
fi
if [ -n "$U0" ]; then
  D=$((U - U0))
  SAME=0
  [ "$D" -gt 20 ] && SAME=1
  if [ -n "$P0" ] && [ "$PID" = "$P0" ] && [ "$D" -gt 0 ]; then SAME=1; fi
  if [ "$SAME" = "1" ]; then
    echo "exit_same u=$U pid=$PID u0=$U0 p0=$P0 d=$D" >> $H 2>/dev/null
    exit 0
  fi
fi

if ! $BB grep -q '^063bd000-.*libObj' /proc/$PID/maps 2>/dev/null; then
  echo "exit_maps u=$U pid=$PID" >> $H 2>/dev/null
  exit 0
fi

W=$($BB dd if=/proc/$PID/mem bs=4 skip=27743559 count=1 2>/dev/null | $BB xxd -p)
if [ "$W" = "79f35ada" ]; then
  echo "exit_injected u=$U pid=$PID" >> $H 2>/dev/null
  exit 0
fi

$BB mkdir -p /tmp_bt 2>/dev/null
if ! $BB mkdir /tmp_bt/.a7c_dep 2>/dev/null; then
  echo "exit_lock u=$U" >> $H 2>/dev/null
  exit 0
fi

echo "$U" > /tmp/.a7c_last_u 2>/dev/null
echo "$PID" > /tmp/.a7c_last_p 2>/dev/null
echo "deploy_start u=$U pid=$PID w=$W" >> $H 2>/dev/null
echo "deploy_start $U" >> $LOG

# ---------------- 1) ko 段 ----------------
KOSKIP=0
if [ -f $G/ko_try.flag ]; then
  N=$($BB cat $G/ko_fail.n 2>/dev/null); [ -z "$N" ] && N=0
  N=$((N+1)); echo "$N" > $G/ko_fail.n 2>/dev/null
  $BB rm -f $G/ko_try.flag 2>/dev/null
  if [ "$N" -ge 3 ]; then
    echo "$U" > $G/ko_blocked.flag 2>/dev/null
    echo "ko_blocked u=$U n=$N" >> $H 2>/dev/null
  else
    echo "ko_retry_skip u=$U n=$N" >> $H 2>/dev/null
  fi
  KOSKIP=1
fi
[ -f $G/ko_blocked.flag ] && KOSKIP=1
[ -f /tmp/no_ko ] && KOSKIP=1

KO=$G/zvc_fl4_203.ko
KOSZ=$($BB wc -c < $KO 2>/dev/null)
if [ "$KOSKIP" = "1" ]; then
  echo "skip_ko u=$U" >> $LOG
elif [ "$KOSZ" != "14252" ]; then
  echo "skip_ko_size=$KOSZ u=$U" >> $H 2>/dev/null
  echo "skip_ko_size" >> $LOG
else
  echo "$U" > $G/ko_try.flag 2>/dev/null
  a=ins;b=mod;$a$b $KO >> $LOG 2>&1
  if $BB grep -q zvc_fl4 /proc/modules 2>/dev/null; then
    $BB rm -f $G/ko_try.flag $G/ko_fail.n 2>/dev/null
    echo "ko_ok u=$U" >> $H 2>/dev/null
    ESZ=$($BB wc -c < $G/zvc_all_sel1.elf 2>/dev/null)
    if [ "$ESZ" != "40960" ]; then
      echo "skip_elf_size=$ESZ u=$U" >> $H 2>/dev/null
    else
      if [ ! -x $G/zvc_all_sel1.elf ]; then
        $BB chmod 755 $G/zvc_all_sel1.elf 2>/dev/null
        echo "exec_fix elf u=$U" >> $H 2>/dev/null
      fi
      [ -x $G/lookctl ] || $BB chmod 755 $G/lookctl 2>/dev/null
      if [ -x $G/zvc_all_sel1.elf ]; then
        $G/zvc_all_sel1.elf >> $LOG 2>&1
        $G/lookctl >> $LOG 2>&1
      else
        echo "skip_elf_noexec u=$U" >> $H 2>/dev/null
      fi
    fi
    echo "ko_chain_done $U" >> $LOG
  else
    $BB rm -f $G/ko_try.flag $G/ko_fail.n 2>/dev/null
    echo "ko_fail u=$U" >> $H 2>/dev/null
  fi
fi
$BB grep zvc_fl4 /proc/modules >> $LOG 2>&1

# ---------------- 2) UI 段 ----------------
UISKIP=0
if [ -f $G/ui_try.flag ]; then
  N=$($BB cat $G/ui_fail.n 2>/dev/null); [ -z "$N" ] && N=0
  N=$((N+1)); echo "$N" > $G/ui_fail.n 2>/dev/null
  $BB rm -f $G/ui_try.flag 2>/dev/null
  if [ "$N" -ge 3 ]; then
    echo "$U" > $G/ui_blocked.flag 2>/dev/null
    echo "ui_blocked u=$U n=$N" >> $H 2>/dev/null
  else
    echo "ui_retry_skip u=$U n=$N" >> $H 2>/dev/null
  fi
  UISKIP=1
fi
[ -f $G/ui_blocked.flag ] && UISKIP=1

PSZ=$($BB wc -c < $G/payload_ui14.bin 2>/dev/null)
HSZ=$($BB wc -c < $G/hook4.bin 2>/dev/null)
UISZ=$($BB wc -c < $G/ui_self20.so 2>/dev/null)
if [ "$UISZ" = "12880" ]; then UI=$G/ui_self20.so; else UI=$G/ui_self16.so; fi
[ "$UISZ" != "12880" ] && echo "ui_fallback sz=$UISZ u=$U" >> $H 2>/dev/null

if [ "$UISKIP" = "1" ]; then
  echo "skip_ui_blocked u=$U" >> $H 2>/dev/null
elif [ "$PSZ" != "688" ] || [ "$HSZ" != "4" ]; then
  echo "skip_ui_badfile p=$PSZ h=$HSZ u=$U" >> $H 2>/dev/null
else
  echo "$U" > $G/ui_try.flag 2>/dev/null
  $BB cp -f $UI /tmp_bt/a7c-look-ui12.so
  echo "ui $UI" >> $LOG
  $BB dd if=$G/payload_ui14.bin of=/proc/$PID/mem bs=1 seek=123005396 >> $LOG 2>&1
  $BB dd if=$G/hook4.bin of=/proc/$PID/mem bs=4 seek=27743559 >> $LOG 2>&1
  V=$($BB dd if=/proc/$PID/mem bs=4 skip=27743559 count=1 2>/dev/null | $BB xxd -p)
  echo "verify=$V" >> $LOG
  $BB sleep 3
  P2=$($BB pidof im.elf 2>/dev/null)
  if [ "$P2" = "$PID" ] && [ "$V" = "79f35ada" ]; then
    $BB rm -f $G/ui_try.flag $G/ui_fail.n 2>/dev/null
    echo "ui_ok u=$U" >> $H 2>/dev/null
  else
    echo "ui_lost_after_patch p2=$P2 v=$V u=$U" >> $H 2>/dev/null
    echo "ui_lost p2=$P2" >> $LOG
  fi
fi

echo ok > /tmp_bt/.a7c_dep/ok
echo "deploy_done u=$U" >> $H 2>/dev/null
echo "deploy_done $U" >> $LOG

# 8) 触摸日志封顶 (v11j)
TSZ=$($BB wc -c < /setting/zvc/look-touch.log 2>/dev/null)
[ -n "$TSZ" ] && [ "$TSZ" -gt 262144 ] && : > /setting/zvc/look-touch.log

T0=$($BB wc -c < /setting/zvc/look-touch.log 2>/dev/null)
echo "touch0 $T0" >> $LOG

reassert() {
  if [ -n "$T0" ]; then
    T1=$($BB wc -c < /setting/zvc/look-touch.log 2>/dev/null)
    if [ -n "$T1" ] && [ "$T1" != "$T0" ]; then
      echo "skip_user_touch $T1" >> $LOG
      return 0
    fi
  fi
  /setting/zvc/lookctl
  echo "reassert $1" >> $LOG
}

( $BB sleep 10; reassert 10; $BB sleep 12; reassert 22 ) >/dev/null 2>&1 &

