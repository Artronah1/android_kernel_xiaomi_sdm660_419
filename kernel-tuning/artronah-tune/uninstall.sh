#!/system/bin/sh
# Artronah Tuning (bouquet) - restore stock runtime values on uninstall.
# Kernel-baked defaults (see v2.18.0-bake-tuning) take over on next boot.

log() { echo "[artronah-tune uninstall] $*" >> /data/adb/artronah-tune.log 2>/dev/null; }

w() { [ -e "$2" ] && echo "$1" > "$2" 2>/dev/null; }

# VM
w 60   /proc/sys/vm/swappiness
w 1    /proc/sys/vm/watermark_scale_factor
w 5792 /proc/sys/vm/min_free_kbytes
w 30   /proc/sys/vm/dirty_ratio
w 0    /proc/sys/vm/dirty_writeback_centisecs
w 0    /proc/sys/vm/page-cluster
w 100  /proc/sys/vm/vfs_cache_pressure

# KSM
w 1  /sys/kernel/mm/ksm/run
w 20 /sys/kernel/mm/ksm/sleep_millisecs

# MGLRU min_ttl (0444 node)
if [ -e /sys/kernel/mm/lru_gen/min_ttl_ms ]; then
    chmod 0666 /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null
    echo 0 > /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null
    chmod 0444 /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null
fi

# eMMC
w bfq /sys/block/mmcblk0/queue/scheduler
w 64  /sys/block/mmcblk0/queue/nr_requests
w 128 /sys/block/mmcblk0/queue/read_ahead_kb

# GPU
w 3 /sys/class/kgsl/kgsl-3d0/devfreq/adrenoboost

# schedutil
w 20000 /sys/devices/system/cpu/cpufreq/policy0/schedutil/down_rate_limit_us
w 20000 /sys/devices/system/cpu/cpufreq/policy4/schedutil/down_rate_limit_us

# NET
w fq_codel /proc/sys/net/core/default_qdisc
w 4294967295 /proc/sys/net/ipv4/tcp_notsent_lowat
w 0 /proc/sys/net/ipv4/tcp_mtu_probing
w 128 /proc/sys/net/core/somaxconn

# lmkd device_config
cmd device_config delete lmkd_native swap_compression_ratio 2>/dev/null
cmd device_config delete lmkd_native thrashing_limit_critical 2>/dev/null
cmd device_config delete activity_manager max_cached_processes 2>/dev/null

# one-shot dexopt guard (so a reinstall re-runs it)
rm -f /data/adb/artronah-tune.dexopt.done 2>/dev/null

log "stock values restored"
