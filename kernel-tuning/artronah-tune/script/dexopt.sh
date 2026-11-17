#!/system/bin/sh
# Artronah Tuning (bouquet) - one-shot dex2oat optimization.
# Ported from the dex2oat-optimize module (rakarmp @Zyarexx), which was an
# obfuscated launcher around these exact commands (recovered via strace).
# Guarded by a flag file: the compile work is idempotent but heavy, so it runs
# once rather than on every boot.

LOG=/data/adb/artronah-tune.log
FLAG=/data/adb/artronah-tune.dexopt.done
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] dexopt: $*" >> "$LOG" 2>/dev/null; }

[ -e "$FLAG" ] && { log "already done (flag present), skip"; exit 0; }

# wait for boot
i=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$i" -lt 300 ]; do
    sleep 2; i=$((i + 1))
done
# wait for user unlock (/storage not writable before)
w=0
while [ ! -d /storage/emulated/0/Android ] && [ "$w" -lt 300 ]; do
    sleep 2; w=$((w + 1))
done
# let the system settle after boot
sleep 30

log "start (one-shot)"
sync

# 1) AOT the primary dex of every package against the profile
cmd package compile -m speed-profile -a         2>/dev/null
# 2) merge secondary dex files
cmd package reconcile-secondary-dex-files -a    2>/dev/null
# 3) AOT secondary dex too
cmd package compile -m speed-profile --secondary-dex -a 2>/dev/null
# 4) precompile app resources' layouts
cmd package compile --compile-layouts -a        2>/dev/null

sync
touch "$FLAG"
log "done"
