#!/system/bin/sh
# Artronah BG Process Limit — boot-completed stage.
#
# Goal: fewer apps kept alive in RAM. On this ROM (tulip, 3GB) the vendor
# /product/etc/build.prop sets ro.config.sdha_apps_bg_max=64 and the platform
# DeviceConfig value activity_manager/max_cached_processes is 64, so AMS keeps
# up to 64 cached ("background") processes. On 2.8GB that is a lot of pressure.
#
# Mechanism (verified on device 20.12.2026):
#   device_config put activity_manager max_cached_processes N
#   -> ActivityManagerConstants picks it up and CUR_MAX_CACHED_PROCESSES
#      becomes N (CUR_MAX_EMPTY_PROCESSES is derived, roughly N/2).
#   The Developer-options "background process limit" (settings global
#   background_process_limit) does NOT affect this on this ROM, and a
#   persist.device_config.* prop does NOT work for this key either, so we use
#   the device_config command directly and re-assert it at boot.
#
# Config:
#   $MODDIR/limit        target cap (default 8). Edit or use apply.sh [N].
#   $MODDIR/disable      touch to skip entirely (leaves current value).
#
# On uninstall we restore the ROM value (64), see uninstall.sh.

MODDIR=${0%/*}
LOG=/data/local/tmp/artronah-bg-limit.log
NS=activity_manager
KEY=max_cached_processes
ROM_VALUE=64

log() { echo "$(date '+%H:%M:%S' 2>/dev/null) $*" >> "$LOG" 2>/dev/null; }

[ -f "$MODDIR/disable" ] && { log "disabled (disable file present)"; exit 0; }

LIMIT=$(cat "$MODDIR/limit" 2>/dev/null)
case "$LIMIT" in
  ''|*[!0-9]*) LIMIT=8 ;;
esac
# Sanity clamp: never 0 (system needs some), never above the ROM value.
[ "$LIMIT" -lt 1 ]   && LIMIT=1
[ "$LIMIT" -gt "$ROM_VALUE" ] && LIMIT=$ROM_VALUE

apply() {
    cmd device_config put "$NS" "$KEY" "$LIMIT" 2>/dev/null
}

cur() { cmd device_config get "$NS" "$KEY" 2>/dev/null; }

log "=== artronah-bg-limit start (target=$LIMIT) ==="
apply
log "device_config $NS/$KEY = $(cur)"

# Some ROMs re-put DeviceConfig / vendor post_boot finishes late. Re-assert for
# ~2 min, like the other Artronah modules, so the cap actually sticks.
i=0
while [ "$i" -lt 40 ]; do
    sleep 3
    [ -f "$MODDIR/disable" ] && { log "disabled mid-run"; exit 0; }
    [ "$(cur)" = "$LIMIT" ] || { apply; log "iter $i re-applied -> $(cur)"; }
    i=$((i + 1))
done

log "final device_config $NS/$KEY = $(cur)"
log "CUR_MAX_CACHED_PROCESSES=$(dumpsys activity settings 2>/dev/null | sed -n 's/.*CUR_MAX_CACHED_PROCESSES=//p')"
log "=== artronah-bg-limit done ==="
