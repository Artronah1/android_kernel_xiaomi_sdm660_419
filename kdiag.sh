#!/system/bin/sh
# kdiag.sh - read-only diagnostics for the open ROM-vs-kernel questions.
# Run as root on the phone:   su -c 'sh /sdcard/kdiag.sh'
# Output: /sdcard/kdiag.txt  (send that file back). Changes nothing on the device.
O=${1:-/sdcard/kdiag.txt}
: > "$O" || { echo "cannot write $O"; exit 1; }

say() { echo "$*" >> "$O"; }
sec() { say ""; say "=== $* ==="; }
run() { say "\$ $*"; ( eval "$*" ) >> "$O" 2>&1; }
has() { command -v "$1" >/dev/null 2>&1; }

sec "identity"
run "uname -a"
run "cat /proc/cmdline"
run "id; getenforce 2>&1"
run "getprop ro.build.fingerprint; getprop ro.build.version.release"

sec "1 lmkd: memory pressure sources"
run "ls -l /proc/pressure 2>&1"
run "cat /proc/pressure/memory /proc/pressure/cpu /proc/pressure/io 2>&1"
run "getprop | grep -i -E 'lmk|lowmemory'"
run "grep -E '^(pgscan|pgsteal|pgfault|pgmajfault|pswp|workingset_refault)' /proc/vmstat | head -30"
run "grep -c . /proc/vmstat"
run "logcat -b all -d 2>&1 | grep -i -E 'lmkd|lowmemorykiller' | head -60"
run "logcat -b all -d 2>&1 | grep -i -E \"Service 'lmkd'|Lost connection to lmkd\" | head"
run "ls /sys/module/lowmemorykiller/parameters 2>&1"

sec "2 wakeups: counts since boot (top 15 by active_count)"
if [ -d /sys/class/wakeup ]; then
  for d in /sys/class/wakeup/*; do
    n=$(cat $d/name 2>/dev/null); a=$(cat $d/active_count 2>/dev/null); t=$(cat $d/total_time_ms 2>/dev/null)
    echo "$a $t $n"
  done | sort -rn | head -15 >> "$O"
else
  say "no /sys/class/wakeup"
fi
run "cat /sys/kernel/wakeup_reasons/last_resume_reason 2>&1"
run "ls /sys/kernel/debug/icnss 2>&1 | head -3"
run "cat /sys/kernel/debug/icnss/stats 2>&1 | head -40"
run "logcat -b all -d 2>&1 | grep -c 'wakealarm_event'"
run "logcat -b all -d 2>&1 | grep -i 'HealthLoop\|health' | head -10"

sec "3 /data filesystem: is the ext4 verity feature set?"
B=/dev/block/bootdevice/by-name/userdata
[ -e $B ] || B=$(readlink -f /dev/block/by-name/userdata 2>/dev/null)
run "mount | grep ' /data '"
if [ -r "$B" ] || [ -b "$B" ]; then
  say "ext4 magic (want 53ef):"; dd if=$B bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 >> "$O"
  say "s_log_block_size (2 = 4096-byte blocks):"; dd if=$B bs=1 skip=1048 count=4 2>/dev/null | od -An -tu4 >> "$O"
  say "feature_ro_compat (verity is bit 0x8000):"; dd if=$B bs=1 skip=1124 count=4 2>/dev/null | od -An -tx4 >> "$O"
else
  say "cannot read $B"
fi
run "logcat -b all -d 2>&1 | grep -c 'fs-verity'"

sec "4 blkio / cgroup files"
run "ls -l /dev/blkio /dev/blkio/background 2>&1 | head -40"
run "cat /dev/blkio/background/blkio.bfq.weight 2>&1"
run "cat /sys/block/mmcblk0/queue/scheduler 2>&1"

sec "5 uclamp ownership"
run "ls -l /dev/cpuctl/top-app /dev/cpuctl/foreground 2>&1 | grep -i -E 'uclamp|total|top-app|foreground'"
run "dmesg 2>&1 | grep -i 'avc' | grep -i -E 'cpuctl|cgroup' | head -5"
run "logcat -b all -d 2>&1 | grep 'cpu.uclamp' | head -5"

sec "6 scheduler capacity vs thermal clamp (run once idle, once after a few minutes of load)"
for c in 0 4; do
  run "echo cpu$c; cat /sys/devices/system/cpu/cpu$c/cpu_capacity /sys/devices/system/cpu/cpu$c/cpufreq/scaling_max_freq /sys/devices/system/cpu/cpu$c/cpufreq/scaling_cur_freq 2>&1"
done
run "for z in /sys/class/thermal/thermal_zone*; do echo \$(cat \$z/type 2>/dev/null) \$(cat \$z/temp 2>/dev/null); done | head -20"

sec "7 rq_stats / cpuidle / zram / gpu"
run "cat /sys/devices/system/cpu/cpu0/rq-stats/def_timer_ms 2>&1"
run "for f in /sys/module/lpm_levels/parameters/*; do echo \$f \$(cat \$f 2>/dev/null); done"
run "cat /sys/devices/system/cpu/cpuidle/current_governor_ro 2>&1"
run "cat /sys/block/zram0/disksize /sys/block/zram0/comp_algorithm 2>&1; cat /proc/swaps"
run "cat /sys/class/kgsl/kgsl-3d0/max_gpuclk /sys/class/kgsl/kgsl-3d0/gpuclk /sys/class/kgsl/kgsl-3d0/devfreq/available_frequencies 2>&1"
run "dmesg 2>&1 | grep -i -E 'GPU OC|overclock|zram'  | head -10"

say ""
say "done: $(date)"
echo "wrote $O"
