#!/system/bin/sh
# Artronah Sched Tune — re-apply scheduler knobs that vendor userspace resets.
#
# Why this exists:
#   /vendor/bin/init.qcom.post_boot.sh (class late_start, oneshot) calls
#   sdm660_sched_schedutil_dcvs() on our soc_id (345) and writes:
#       policy0/schedutil/up_rate_limit_us   = 0
#       policy0/schedutil/down_rate_limit_us = 0
#       policy4/schedutil/up_rate_limit_us   = 0
#       policy4/schedutil/down_rate_limit_us = 0
#   That runs AFTER the governor is initialised, so the kernel default
#   (500us up / 10000us down) is wiped every boot. With 0/0 schedutil
#   re-evaluates the OPP on every wakeup and the frequency dives between
#   frames (Silver 1612<->633, Gold 1804<->1401).
#
# This module runs at the boot-completed stage, i.e. after post_boot.sh,
# and restores the limits. It re-checks for a few seconds because the
# post_boot service is oneshot and may still be finishing.

LOG=/data/local/tmp/artronah-sched-tune.log
WB=/sys/devices/system/cpu/cpufreq

log() { echo "$(date '+%H:%M:%S') $*" >> "$LOG" 2>/dev/null; }

# up 500us, down 10000us on both policies.
UP=500
DOWN=10000

apply() {
    for p in policy0 policy4; do
        [ -w "$WB/$p/schedutil/up_rate_limit_us" ]   || continue
        echo "$UP"   > "$WB/$p/schedutil/up_rate_limit_us"
        echo "$DOWN" > "$WB/$p/schedutil/down_rate_limit_us"
    done
    # Make sure the governor is schedutil (post_boot already does this, but
    # switching governor resets the limits, so this is idempotent insurance).
    for p in policy0 policy4; do
        [ -w "$WB/$p/scaling_governor" ] || continue
        cur=$(cat "$WB/$p/scaling_governor" 2>/dev/null)
        if [ "$cur" != "schedutil" ]; then
            echo schedutil > "$WB/$p/scaling_governor"
        fi
    done
    # Re-assert after a possible governor switch.
    for p in policy0 policy4; do
        [ -w "$WB/$p/schedutil/up_rate_limit_us" ]   || continue
        echo "$UP"   > "$WB/$p/schedutil/up_rate_limit_us"
        echo "$DOWN" > "$WB/$p/schedutil/down_rate_limit_us"
    done
}

verify() {
    for p in policy0 policy4; do
        u=$(cat "$WB/$p/schedutil/up_rate_limit_us" 2>/dev/null)
        d=$(cat "$WB/$p/schedutil/down_rate_limit_us" 2>/dev/null)
        log "$p up=$u down=$d"
    done
}

log "=== artronah-sched-tune start ==="
apply
verify

# post_boot.sh is oneshot; give it a few seconds, then re-assert if it
# wiped us again after our first pass.
i=0
while [ "$i" -lt 10 ]; do
    sleep 3
    for p in policy0 policy4; do
        u=$(cat "$WB/$p/schedutil/up_rate_limit_us" 2>/dev/null)
        if [ "$u" = "0" ]; then
            log "$p was reset to 0, re-applying (iter $i)"
            apply
            break
        fi
    done
    i=$((i+1))
done
verify
log "=== artronah-sched-tune done ==="
