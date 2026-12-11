#!/bin/sh
# v11k (2026-12-12) 基于 v11j，部署结果不变，只修三处"看得见的风险"：
#   9) 钩子前置校验 : 打补丁前先读 0x69D551C 处的 4 字节。只接受两种值：
#                     fff742ff（2.03 原厂指令）或 79f35ada（本方案已注入）。
#                     其它值一律视为"固件变了/地址错了"，整个 UI 段跳过并记 hook_unknown，
#                     绝不在未知指令上覆盖字节。
#  10) 触摸后才算验收: 打完补丁不再立刻删除 ui_try.flag，而是记一个 sw.log 基线，
#                     等第一次触摸（sw.log 增长）后再等 8 秒确认 im.elf 还活着，
#                     才写 ui_touch_ok 并清标志。
#                     下次开机若 ui_try.flag 还在且没有 ui_touch_ok：
#                       sw.log 比基线大 -> 说明上次死在触摸上，累计 ui_fail.n（3 次永久停用）
#                       sw.log 没变化   -> 说明上次根本没摸屏幕，不算失败，直接清标志
#  11) preload 体检放宽：同时接受 autoexec 路线 21 字节（/tmp/a7c-autoexec.so）
#                     与 S1 路线 30 字节（/setting/zvc/a7c_s1_launch.so），
#                     另加 sw.log 64KB 封顶。
BB=/bin/busybox
LOG=/tmp_bt/a7c-boot-deploy.log
H=/setting/zvc/deploy-history.log
G=/setting/zvc

# 7) LOG 封顶
LSZ=$($BB wc -c < $LOG 2>/dev/null)
[ -n "$LSZ" ] && [ "$LSZ" -gt 65536 ] && : > $LOG

# 4) 日志封顶
SZ=$($BB wc -c < $H 2>/dev/null)
[ -n "$SZ" ] && [ "$SZ" -gt 65536 ] && : > $H

U=$($BB cat /proc/uptime)
U=${U%%.*}
echo "enter u=$U" >> $H 2>/dev/null

# 5) preload 体检(只读，不改内容)；11) 两条自启路线都认：
#    autoexec 路线 /tmp/a7c-autoexec.so        = 21 字节
#    S1 路线     /setting/zvc/a7c_s1_launch.so = 30 字节
PS=$($BB wc -c < /etc/ld.so.preload 2>/dev/null)
case "$PS" in
  21|30) ;;
  *) echo "warn_preload_sz=$PS u=$U" >> $H 2>/dev/null ;;
esac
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

# 9) 钩子前置校验：只认原厂指令，其余一律不碰
HBAD=0
case "$W" in
  fff742ff) ;;
  *) HBAD=1; echo "hook_unknown=$W u=$U pid=$PID" >> $H 2>/dev/null ;;
esac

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
  if [ -f $G/ui_touch_ok ]; then
    # 上次会话触摸后活满 8 秒，属于正常结束，不算失败
    $BB rm -f $G/ui_try.flag $G/ui_touch_ok $G/ui_base 2>/dev/null
    echo "ui_prev_ok u=$U" >> $H 2>/dev/null
  else
    B0=$($BB cat $G/ui_base 2>/dev/null); [ -z "$B0" ] && B0=0
    S0=$($BB wc -c < /setting/zvc/sw.log 2>/dev/null); [ -z "$S0" ] && S0=0
    if [ "$S0" -gt "$B0" ]; then
      N=$($BB cat $G/ui_fail.n 2>/dev/null); [ -z "$N" ] && N=0
      N=$((N+1)); echo "$N" > $G/ui_fail.n 2>/dev/null
      if [ "$N" -ge 3 ]; then
        echo "$U" > $G/ui_blocked.flag 2>/dev/null
        echo "ui_blocked u=$U n=$N" >> $H 2>/dev/null
      else
        echo "ui_died_on_touch u=$U n=$N base=$B0 now=$S0" >> $H 2>/dev/null
      fi
      UISKIP=1
    else
      echo "ui_prev_untouched u=$U base=$B0 now=$S0" >> $H 2>/dev/null
    fi
    $BB rm -f $G/ui_try.flag 2>/dev/null
  fi
fi
[ -f $G/ui_blocked.flag ] && UISKIP=1

PSZ=$($BB wc -c < $G/payload_ui14.bin 2>/dev/null)
HSZ=$($BB wc -c < $G/hook4.bin 2>/dev/null)
UISZ=$($BB wc -c < $G/ui_self20.so 2>/dev/null)
if [ "$UISZ" = "12880" ]; then UI=$G/ui_self20.so; else UI=$G/ui_self16.so; fi
[ "$UISZ" != "12880" ] && echo "ui_fallback sz=$UISZ u=$U" >> $H 2>/dev/null

if [ "$UISKIP" = "1" ]; then
  echo "skip_ui_blocked u=$U" >> $H 2>/dev/null
elif [ "$HBAD" = "1" ]; then
  echo "skip_ui_hook_unknown u=$U" >> $H 2>/dev/null
elif [ "$PSZ" != "688" ] || [ "$HSZ" != "4" ]; then
  echo "skip_ui_badfile p=$PSZ h=$HSZ u=$U" >> $H 2>/dev/null
else
  echo "$U" > $G/ui_try.flag 2>/dev/null
  # 11) sw.log 封顶
  TSZ=$($BB wc -c < /setting/zvc/sw.log 2>/dev/null); [ -z "$TSZ" ] && TSZ=0
  if [ "$TSZ" -gt 65536 ]; then : > /setting/zvc/sw.log; TSZ=0; fi
  echo "$TSZ" > $G/ui_base 2>/dev/null
  $BB rm -f $G/ui_touch_ok 2>/dev/null
  $BB cp -f $UI /tmp_bt/a7c-look-ui12.so
  echo "ui $UI" >> $LOG
  $BB dd if=$G/payload_ui14.bin of=/proc/$PID/mem bs=1 seek=123005396 >> $LOG 2>&1
  $BB dd if=$G/hook4.bin of=/proc/$PID/mem bs=4 seek=27743559 >> $LOG 2>&1
  V=$($BB dd if=/proc/$PID/mem bs=4 skip=27743559 count=1 2>/dev/null | $BB xxd -p)
  echo "verify=$V" >> $LOG
  $BB sleep 3
  P2=$($BB pidof im.elf 2>/dev/null)
  if [ "$P2" = "$PID" ] && [ "$V" = "79f35ada" ]; then
    $BB rm -f $G/ui_fail.n 2>/dev/null
    echo "ui_ok u=$U" >> $H 2>/dev/null
    # 10) 触摸后再验收：等 sw.log 首次增长，再等 8 秒看 im.elf 是否还活着
    (
      B0=$TSZ
      n=0
      while [ $n -lt 1200 ]; do
        S=$($BB wc -c < /setting/zvc/sw.log 2>/dev/null); [ -z "$S" ] && S=0
        if [ "$S" -gt "$B0" ]; then
          $BB sleep 8
          if [ -n "$($BB pidof im.elf 2>/dev/null)" ]; then
            echo "ui_touch_ok u=$U" >> $H 2>/dev/null
            echo ok > $G/ui_touch_ok 2>/dev/null
            $BB rm -f $G/ui_try.flag 2>/dev/null
          else
            echo "ui_died_on_touch_live u=$U" >> $H 2>/dev/null
          fi
          break
        fi
        $BB sleep 1
        n=$((n+1))
      done
    ) &
  else
    echo "ui_lost_after_patch p2=$P2 v=$V u=$U" >> $H 2>/dev/null
    echo "ui_lost p2=$P2" >> $LOG
  fi
fi

echo ok > /tmp_bt/.a7c_dep/ok
echo "deploy_done u=$U" >> $H 2>/dev/null
echo "deploy_done $U" >> $LOG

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
