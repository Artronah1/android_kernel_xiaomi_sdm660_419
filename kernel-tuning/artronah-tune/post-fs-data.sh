#!/system/bin/sh
# Artronah Tuning (bouquet) - post-fs-data stage.
# Early pass: create zram and set values that are safe before boot completes.
MODDIR=${0%/*}
[ -x "$MODDIR/script/tune.sh" ] || chmod 0755 "$MODDIR/script/tune.sh"
sh "$MODDIR/script/tune.sh" early
