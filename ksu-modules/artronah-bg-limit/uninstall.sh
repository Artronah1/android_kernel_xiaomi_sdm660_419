#!/system/bin/sh
# Artronah BG Process Limit — uninstall cleanup.
# Restore the ROM's original cached-process cap. The ROM ships this as 64
# (vendor /product/etc/build.prop: ro.config.sdha_apps_bg_max=64), stored as
# the DeviceConfig value activity_manager/max_cached_processes.
# NOTE: `device_config delete` would drop it to the platform default (1024),
# which is NOT what the ROM had, so we put the ROM value back explicitly.

NS=activity_manager
KEY=max_cached_processes
ROM_VALUE=64

cmd device_config put "$NS" "$KEY" "$ROM_VALUE" >/dev/null 2>&1
echo "artronah-bg-limit: restored $NS/$KEY=$(cmd device_config get "$NS" "$KEY" 2>/dev/null)"

true
