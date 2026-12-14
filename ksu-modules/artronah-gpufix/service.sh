#!/system/bin/sh
# artronah-gpufix: start the holder/repair daemon (idempotent).
#
# The daemon (hold.sh) holds an open fd on the real gpu_model kernfs node so the
# inode is never evicted, and re-applies the label if it ever drifts (e.g. after
# a kgsl re-probe or heavy memory pressure). service.sh runs at the late_start
# service stage, before boot completes and before the app storm.
MODDIR=${0%/*}
HOLD="$MODDIR/hold.sh"
PIDF="$MODDIR/hold.pid"

# already running?
if [ -f "$PIDF" ]; then
  PID=$(cat "$PIDF" 2>/dev/null)
  [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null && exit 0
fi

[ -f "$HOLD" ] || exit 0
chmod 0755 "$HOLD" 2>/dev/null

# detach into its own session so it survives this script and init exiting
setsid /system/bin/sh "$HOLD" >/dev/null 2>&1 &
sleep 1

PID=$(cat "$PIDF" 2>/dev/null)
echo "artronah-gpufix: service started holder pid=${PID:-?}" > /dev/kmsg 2>/dev/null
