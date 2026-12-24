#!/system/bin/sh
# Artronah BG Process Limit — apply now, without a reboot.
#
# Usage:
#   su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh"      # use saved limit
#   su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh 12"   # set + apply 12
#   su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh 0"    # restore ROM (64)

MODDIR=$(cd "$(dirname "$0")" && pwd)
NS=activity_manager
KEY=max_cached_processes
ROM_VALUE=64

if [ -n "$1" ]; then
    case "$1" in
        *[!0-9]*) echo "usage: apply.sh [N]  (0 restores ROM value $ROM_VALUE)" >&2; exit 2 ;;
    esac
    if [ "$1" = "0" ]; then
        echo "$ROM_VALUE" > "$MODDIR/limit"
        cmd device_config put "$NS" "$KEY" "$ROM_VALUE"
        echo "restored ROM value: $ROM_VALUE"
        cmd device_config get "$NS" "$KEY"
        exit 0
    fi
    echo "$1" > "$MODDIR/limit"
fi

LIMIT=$(cat "$MODDIR/limit" 2>/dev/null)
case "$LIMIT" in
    ''|*[!0-9]*) LIMIT=8 ;;
esac
[ "$LIMIT" -lt 1 ] && LIMIT=1
[ "$LIMIT" -gt "$ROM_VALUE" ] && LIMIT=$ROM_VALUE

cmd device_config put "$NS" "$KEY" "$LIMIT"
echo "device_config $NS/$KEY = $(cmd device_config get "$NS" "$KEY")"
sleep 1
echo "CUR_MAX_CACHED_PROCESSES=$(dumpsys activity settings 2>/dev/null | sed -n 's/.*CUR_MAX_CACHED_PROCESSES=//p')"
