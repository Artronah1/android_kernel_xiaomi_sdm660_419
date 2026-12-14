#!/system/bin/sh
# artronah-gpufix: teardown on uninstall / disable.
# Nothing was modified in the policy or filesystem; just make sure the holder
# daemon stops so no fd is left pinned.
MODDIR=${0%/*}
PIDF="$MODDIR/hold.pid"
if [ -f "$PIDF" ]; then
  PID=$(cat "$PIDF" 2>/dev/null)
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  rm -f "$PIDF" 2>/dev/null
fi
echo "artronah-gpufix: uninstall, holder stopped" > /dev/kmsg 2>/dev/null
