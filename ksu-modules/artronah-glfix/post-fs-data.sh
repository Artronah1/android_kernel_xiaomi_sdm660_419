#!/system/bin/sh
# artronah-glfix: force debug.sf.enable_gl_backpressure=0 BEFORE SurfaceFlinger starts.
# Vendor /vendor/build.prop sets it to 1; SF reads it once at startup, so it must be
# overridden here (post-fs-data runs after property load, before late_start services).
MODDIR=${0%/*}
RP=/data/adb/ksu/bin/resetprop

"$RP" debug.sf.enable_gl_backpressure 0 2>/dev/null || \
	"$RP" -n debug.sf.enable_gl_backpressure 0 2>/dev/null

echo "artronah-glfix: post-fs-data set gl_backpressure=$(getprop debug.sf.enable_gl_backpressure)" > /dev/kmsg 2>/dev/null
