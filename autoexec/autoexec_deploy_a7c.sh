#!/bin/sh
# a7c boot deploy: load zvc module, fill 18 slots, inject LOOK overlay hook.
BB=/bin/busybox
LOG=/tmp/a7c-boot-deploy.log
echo "deploy_start $(cat /proc/uptime)" >> $LOG

n=0
PID=""
while [ $n -lt 90 ]; do
  PID=$($BB pidof im.elf 2>/dev/null)
  if [ -n "$PID" ] && $BB grep -q libObj.so /proc/$PID/maps 2>/dev/null; then
    break
  fi
  PID=""
  $BB sleep 1
  n=$((n+1))
done
echo "im_pid=$PID wait=$n" >> $LOG
[ -z "$PID" ] && exit 0

a=ins;b=mod;$a$b /setting/zvc/zvc_fl4_203.ko >> $LOG 2>&1
/setting/zvc/zvc_all_sel1.elf >> $LOG 2>&1
/setting/zvc/lookctl >> $LOG 2>&1

$BB mkdir -p /tmp_bt
$BB cp -f /setting/zvc/ui2_self.so /tmp_bt/a7c-look-ui5.so
$BB dd if=/setting/zvc/payload_ui7.bin of=/proc/$PID/mem bs=1 seek=123005396 >> $LOG 2>&1
$BB dd if=/setting/zvc/hook4.bin of=/proc/$PID/mem bs=4 seek=27743559 >> $LOG 2>&1
$BB dd if=/proc/$PID/mem bs=4 skip=27743559 count=1 2>/dev/null | $BB xxd >> $LOG 2>&1
echo "deploy_done $(cat /proc/uptime)" >> $LOG
