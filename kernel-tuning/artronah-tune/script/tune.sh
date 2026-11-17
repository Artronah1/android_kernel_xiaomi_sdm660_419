#!/system/bin/sh
# Artronah Tuning (bouquet) - consolidated runtime tuner.
# Supersedes the SkyScene memory module: zram + VM/MGLRU/KSM + I/O + f2fs +
# GPU + schedutil + power + NET + lmkd, in one script.
#
# Why this runs late: /vendor/bin/init.qcom.post_boot.sh (qcom-post-boot, late_start)
# and /vendor/etc/init/hw/init.qcom.power.rc (on sys.boot_completed=1 -> enable-low-power)
# write swappiness / watermark_scale_factor / page-cluster / read_ahead *after* the
# early boot. Every writer is root, so the LAST writer wins. service.sh waits for
# boot_completed and this script re-applies, so the vendor values lose the race.
#
# Conflict table (Artronah target vs SkyScene, which this replaces):
#   swappiness               100 vs 60   -> 100
#   watermark_scale_factor    15 vs 1    -> 15
#   min_free_kbytes         8192 vs 5792 -> 8192
#   dirty_ratio               20 vs 30   -> 20
#   dirty_writeback_centisecs 600 vs 0   -> 600
#   page-cluster               3 vs 0    -> 3
#   lru_gen/min_ttl_ms      2000 vs 0    -> 2000
#   read_ahead_kb            256 vs 512  -> 256
#   nr_requests              128 vs 256  -> 128
#   scheduler              kyber vs bfq  -> kyber
# All other SkyScene runtime bits are carried over verbatim (see per-section notes).

MODDIR=${0%/*}
LOG=/data/adb/artronah-tune.log
ZRAM=/sys/block/zram0
ZRAM_DEV=/dev/block/zram0
EMMC=/sys/block/mmcblk0/queue
VM=/proc/sys/vm
MM=/sys/kernel/mm
GC_F2FS=/dev/sys/fs/by-name/userdata   # symlink -> /sys/fs/f2fs/mmcblk0p64 (/data)
LMK_CONF=lmkd_native

# Absolute toybox binaries. Under KernelSU the module runs as "busybox sh", and
# busybox ash resolves a bare 'swapon'/'mkswap'/'swapoff' to its own applets
# (they win over PATH). This busybox build (1.36.1.1 topjohnwu) has no '-p' for
# swapon, so the old bare 'swapon -p 32758' failed with "invalid option -- p"
# and, hidden behind 2>/dev/null, left zram0 without swap. Toybox (-p capable)
# never had the problem, hence the explicit paths.
SWAPON=/system/bin/swapon
SWAPOFF=/system/bin/swapoff
MKSWAP=/system/bin/mkswap

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG" 2>/dev/null; }

# w <value> <path> [label] [opts]
#   opts may contain 'rw' to temporarily chmod 0666 (0444 node), restore after.
w() {
    v="$1"; p="$2"; l="$3"; o="$4"
    [ -e "$p" ] || { [ -n "$l" ] && log "MISS ${l:-$p}"; return; }
    old="$(cat "$p" 2>/dev/null)"
    case "$o" in *rw*) chmod 0666 "$p" 2>/dev/null ;; esac
    if echo "$v" > "$p" 2>/dev/null; then
        new="$(cat "$p" 2>/dev/null)"
        case "$o" in *rw*) chmod 0444 "$p" 2>/dev/null ;; esac
        [ "$old" != "$new" ] && log "OK   ${l:-$p}: $old -> $new"
    else
        case "$o" in *rw*) chmod 0444 "$p" 2>/dev/null ;; esac
        # read-only node that already holds the wanted value (or a formatted
        # form of it, e.g. mem_sleep "s2idle [deep]"): not an error.
        case "$old" in
            *"$v"*) log "KEEP ${l:-$p}: already '$old'" ;;
            *) log "FAIL ${l:-$p}: cannot set '$v' (cur='$old')" ;;
        esac
    fi
}

# ------------------------------------------------------------------ zram ----
# 3 GiB, zstd, primary swap. Not a RAM reservation: zram is sparse, so a 3 GiB
# device that is never filled costs only the compressed bytes actually stored
# (~4.3x zstd observed). The bigger window is the point - the app set gets a
# budget it does not exhaust, so reclaim throttles instead of the system
# stalling once swap fills.
#
# Who else owns zram: /vendor/bin/init.qcom.post_boot.sh configure_zram_parameters()
# runs on sys.boot_completed and rebuilds zram0 to 50% of RAM (1.5 GiB here)
# with its own mkswap/swapon. It fires before service.sh's boot_completed+20s
# pass, so when we get there the device is already active at the wrong size.
# We therefore rebuild to ZRAM_SIZE ourselves - but only while the live swap
# is still nearly empty, because swapoff has to pull every swapped page back
# into RAM and a resize must never be the thing that stalls the system.
ZRAM_SIZE=3221225472   # 3 GiB
# Below this many kB in use, a swapoff + rebuild is effectively free.
ZRAM_REBUILD_MAX_KB=204800

setup_zram() {
    cur="$(cat $ZRAM/disksize 2>/dev/null)"
    active="$(grep -c "zram0" /proc/swaps 2>/dev/null)"
    used_kb="$(awk '$1=="/dev/block/zram0"{print $4}' /proc/swaps 2>/dev/null)"

    if [ "$active" = "1" ] && [ "$cur" = "$ZRAM_SIZE" ]; then
        log "zram already 3G/zstd and active"
    elif [ "$active" = "1" ] && [ "${used_kb:-0}" -gt "$ZRAM_REBUILD_MAX_KB" ]; then
        # Resizing now would pull every swapped page back into RAM - leave the
        # working (smaller) swap in place rather than risk a stall.
        log "zram: $cur wanted $ZRAM_SIZE but ${used_kb}kB in use - keeping active swap"
    else
        [ "$active" = "1" ] && log "zram: rebuilding $cur -> $ZRAM_SIZE (${used_kb:-0}kB in use)"
        for dev in $(awk '/^\//{print $1}' /proc/swaps 2>/dev/null); do
            $SWAPOFF "$dev" 2>>$LOG
        done
        [ -e $ZRAM/reset ] && echo 1 > $ZRAM/reset 2>/dev/null
        echo zstd  > $ZRAM/comp_algorithm 2>/dev/null
        echo $ZRAM_SIZE > $ZRAM/disksize 2>/dev/null
        [ -e /sys/kernel/slab/zs_handle ] && echo 0 > /sys/kernel/slab/zs_handle/store_user
        [ -e /sys/kernel/slab/zspage ]   && echo 0 > /sys/kernel/slab/zspage/store_user
        $MKSWAP $ZRAM_DEV 2>>$LOG
        $SWAPON -p 32758 $ZRAM_DEV 2>>$LOG
        new="$(cat $ZRAM/disksize 2>/dev/null)"
        log "zram rebuilt: $new $(cat $ZRAM/comp_algorithm)"
        [ "$new" = "$ZRAM_SIZE" ] || log "zram WARN: kernel forced $new (wanted $ZRAM_SIZE)"
        [ "$(grep -c zram0 /proc/swaps)" = "1" ] || log "zram ERROR: swap not active after rebuild"
    fi
    # zram is random-access: disable read-ahead
    [ -e $ZRAM/queue/read_ahead_kb ] && echo 0 > $ZRAM/queue/read_ahead_kb 2>/dev/null
}

# -------------------------------------------------------------- memory -----
apply_vm() {
    # Artronah targets (win over SkyScene)
    w 100  $VM/swappiness                swappiness
    w 15   $VM/watermark_scale_factor    watermark_scale_factor
    w 8192 $VM/min_free_kbytes           min_free_kbytes
    w 20   $VM/dirty_ratio               dirty_ratio
    w 600  $VM/dirty_writeback_centisecs dirty_writeback_centisecs
    w 3    $VM/page-cluster              page-cluster
    w 120  $VM/vfs_cache_pressure        vfs_cache_pressure

    # KSM off - MGLRU + zram handle reclaim; free the CPU cycles
    w 0  $MM/ksm/run             ksm_run
    w 40 $MM/ksm/sleep_millisecs ksm_sleep_ms

    # MGLRU: on, hold freshly evicted pages 2s (node is 0444 -> rw)
    w Y    $MM/lru_gen/enabled    lru_gen_enabled    rw
    w 2000 $MM/lru_gen/min_ttl_ms lru_gen_min_ttl_ms rw
    w true $MM/swap/vma_ra_enabled      vma_ra_enabled rw

    # --- carried over from SkyScene (non-conflicting) ---
    # NOTE: dirty_background_ratio / dirty_expire_centisecs are named
    # dirty_*_nosys and read-only in this kernel; they already default to the
    # SkyScene targets (10 / 3000), so nothing to set.
    w 0    $VM/extra_free_kbytes           extra_free_kbytes
    w 1    $VM/oom_kill_allocating_task    oom_kill_allocating_task
    w 0    $VM/panic_on_oom                panic_on_oom
    w 0    $VM/oom_dump_tasks              oom_dump_tasks
    w 0    $VM/block_dump                  block_dump
    w 30   $VM/stat_interval               stat_interval
    w 0    $VM/legacy_va_layout            legacy_va_layout
    w 0    $VM/laptop_mode                 laptop_mode
    w 0    $VM/compact_unevictable_allowed compact_unevictable_allowed
    w 0    $VM/compaction_proactiveness    compaction_proactiveness
}

# ----------------------------------------------------------- reclaim sched --
# Carry over the SkyScene reclaim-thread tuning. On our 2-cluster topology
# (policy0+policy4, no policy6/7) SkyScene selects mask "ff" (all 8 CPUs).
apply_reclaim_sched() {
    mask=ff
    for name in kswapd oom_reaper kcompactd; do
        found=0
        for d in /proc/[0-9]*; do
            c="$(cat "$d/comm" 2>/dev/null)"
            case "$c" in
                ${name}*) found=1 ;;
                *) continue ;;
            esac
            for t in "$d"/task/*; do
                taskset -p "$mask" "${t##*/}" >/dev/null 2>&1
            done
            renice -n -2 -p "${d##*/}" >/dev/null 2>&1
        done
        [ "$found" = "0" ] && log "MISS reclaim thread $name"
    done
}

# ------------------------------------------------------------------ I/O ----
apply_io() {
    w kyber $EMMC/scheduler      mmc_scheduler
    w 128  $EMMC/nr_requests     mmc_nr_requests
    w 256  $EMMC/read_ahead_kb   mmc_read_ahead_kb
    # f2fs (/data): keep the checkpoint interval (must exceed dirty_expire_centisecs)
    # to improve idle-time power efficiency. gc_urgent_sleep_time / iostat_enable
    # are not present in this kernel config (no F2FS_IOSTAT), skipped by w().
    w 6000 $GC_F2FS/cp_interval          f2fs_cp_interval
}

# --------------------------------------------------------------- power -----
apply_power() {
    w deep /sys/power/mem_sleep          mem_sleep
    w 1000 /sys/power/pm_freeze_timeout  pm_freeze_timeout
    [ -e /dev/freezer/frozen/freezer.killable ] && \
        w 1 /dev/freezer/frozen/freezer.killable freezer_killable
}

# ------------------------------------------------------------------ GPU ----
apply_gpu() {
    w 1 /sys/class/kgsl/kgsl-3d0/devfreq/adrenoboost adrenoboost
    w 0 /sys/class/kgsl/kgsl-3d0/force_clk_on  gpu_force_clk_on
    w 0 /sys/class/kgsl/kgsl-3d0/force_bus_on  gpu_force_bus_on
    w 0 /sys/class/kgsl/kgsl-3d0/force_rail_on gpu_force_rail_on
}

# --------------------------------------------------------------- sched -----
apply_sched() {
    w 10000 /sys/devices/system/cpu/cpufreq/policy0/schedutil/down_rate_limit_us sugov0_down
    w 10000 /sys/devices/system/cpu/cpufreq/policy4/schedutil/down_rate_limit_us sugov4_down
}

# ------------------------------------------------------------------ NET ----
apply_net() {
    w fq      /proc/sys/net/core/default_qdisc     default_qdisc
    w 131072  /proc/sys/net/ipv4/tcp_notsent_lowat tcp_notsent_lowat
    w 1       /proc/sys/net/ipv4/tcp_mtu_probing   tcp_mtu_probing
    w 1024    /proc/sys/net/core/somaxconn         somaxconn
}

# ------------------------------------------------------------------ lmkd ---
apply_lmkd() {
    # zstd -> swap compression ratio 5 (from SkyScene's algorithm table)
    cmd device_config put $LMK_CONF swap_compression_ratio 5 2>/dev/null
    cmd device_config put $LMK_CONF thrashing_limit_critical 85 2>/dev/null
    # <=3GB RAM tier
    cmd device_config put activity_manager max_cached_processes 64 2>/dev/null
    cmd device_config put runtime_native_boot pin_camera false 2>/dev/null
}

# ============================================================ main =========
log "===== artronah-tune: stage=$1 ====="

apply_vm
apply_io
apply_power
apply_gpu
apply_sched
apply_net

case "$1" in
    early)
        # post-fs-data: values only; zram is built late so the vendor
        # resize/mkswap in post_boot cannot clobber an active device.
        ;;
    lazy)
        # service.sh after boot_completed: build zram, then re-apply once more
        # after the vendor late_start hooks have settled, to win the race.
        setup_zram
        apply_lmkd
        apply_reclaim_sched
        sleep 20
        apply_vm
        apply_io
        apply_power
        apply_gpu
        apply_sched
        apply_net
        setup_zram   # verify; no-op if still correct
        ;;
    *)
        log "unknown stage '$1'"
        ;;
esac

log "===== artronah-tune: stage=$1 done ====="
