#!/system/bin/sh
# Artronah Tuning (bouquet) - service (late boot) stage.
# Waits for boot_completed and then settles, so this pass runs AFTER
# /vendor/bin/init.qcom.post_boot.sh and init.qcom.power.rc (enable-low-power),
# which is what makes the vendor overwrites lose the "last writer" race.
MODDIR=${0%/*}

i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 180 ]; do
    sleep 1; i=$((i + 1))
done
# vendor post_boot fires on boot_completed; give it and netd/thermal time to settle
sleep 20

# runtime props that lmkd/init may have re-read late
# thrashing_limit 70 -> 85: let zram fill and refault more before lmkd starts
#   killing cached apps.
# swap_free_low_percentage 2 -> 1: only kill when swap is nearly exhausted.
resetprop ro.lmk.thrashing_limit 85 2>/dev/null
resetprop ro.lmk.swap_free_low_percentage 1 2>/dev/null

[ -x "$MODDIR/script/tune.sh" ] || chmod 0755 "$MODDIR/script/tune.sh"
sh "$MODDIR/script/tune.sh" lazy

# one-shot dex2oat pass (heavy; runs only once, guarded by a flag file).
# Started in the background so it never blocks the module's own boot path.
[ -x "$MODDIR/script/dexopt.sh" ] || chmod 0755 "$MODDIR/script/dexopt.sh"
( sh "$MODDIR/script/dexopt.sh" ) &
