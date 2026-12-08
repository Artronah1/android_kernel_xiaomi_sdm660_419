#!/system/bin/sh
# artronah-glfix: late re-assert (belt & suspenders) after boot has settled.
MODDIR=${0%/*}
RP=/data/adb/ksu/bin/resetprop

# give boot a moment, then re-assert; also nudge SF only if it somehow reads 1
sleep 20
"$RP" debug.sf.enable_gl_backpressure 0 2>/dev/null

VAL=$(getprop debug.sf.enable_gl_backpressure)
echo "artronah-glfix: service re-asserted gl_backpressure=$VAL" > /dev/kmsg 2>/dev/null
