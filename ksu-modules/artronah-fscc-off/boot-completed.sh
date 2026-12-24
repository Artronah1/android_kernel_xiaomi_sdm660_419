#!/system/bin/sh
# Artronah FSCC Off — boot-completed stage.
#
# FSCC (fscache-ctrl) is SkyScene's File System Cache Control: it mlock()s hot
# system files (framework.jar, services.jar, ext.jar, telephony-common.jar, a
# set of .so, apex java libs, libGLESv2_adreno.so) into RAM as Unevictable, so
# the kernel can never reclaim them. Measured on this device: Mlocked ~347MB,
# of which ~93MB is fscache-ctrl's own locked set; killing it drops Mlocked by
# ~63MB and frees ~78MB MemAvailable (verified 20.12.2026).
#
# SkyScene's mem_opt_main.sh runs `fscc_stop; fscc_start` unconditionally in its
# late_start service.sh (no panel toggle), so FSCC comes back every boot. This
# boot-completed hook (runs after late_start) kills it and re-asserts for ~2min,
# mirroring the other Artronah modules, in case a vendor stage restarts it.
#
# Config:
#   $MODDIR/disable      touch to skip entirely (leaves FSCC running).
#
# Reversible: uninstall the module and FSCC simply runs again next boot.

MODDIR=${0%/*}
LOG=/data/local/tmp/artronah-fscc-off.log
TARGET=fscache-ctrl

log() { echo "$(date '+%H:%M:%S' 2>/dev/null) $*" >> "$LOG" 2>/dev/null; }

[ -f "$MODDIR/disable" ] && { log "disabled (disable file present)"; exit 0; }

mlocked() { grep -i '^Mlocked:' /proc/meminfo 2>/dev/null | tr -dc '0-9'; }

log "=== artronah-fscc-off start (mlocked=$(mlocked)kB) ==="

i=0
while [ "$i" -lt 40 ]; do
    if [ -n "$(pidof "$TARGET" 2>/dev/null)" ]; then
        killall "$TARGET" 2>/dev/null
        log "iter $i: killed $TARGET -> mlocked=$(mlocked)kB"
    fi
    i=$((i + 1))
    sleep 3
done

log "final: pidof $TARGET = [$(pidof "$TARGET" 2>/dev/null)] mlocked=$(mlocked)kB"
log "=== artronah-fscc-off done ==="
