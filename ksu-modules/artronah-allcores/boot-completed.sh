#!/system/bin/sh
# artronah-allcores — cpuset allocator + GPU unblock (re-asserts boot writes).
#
# Two independent things happen here:
#
# 1) CPUSET LAYOUT (per MODE)
#    The ROM (AOSP task_profiles.json + vendor init.qcom.power.rc "low-RAM"
#    branch) pins background/system-background/restricted to the little cluster
#    (0-3) at sys.boot_completed=1. This module re-writes the tree per MODE
#    after that, re-asserting for ~2 min because the vendor write races the
#    KernelSU boot-completed stage (observed resetting us at 17:37 -> 17:39).
#
#    MODE lives in  $MODDIR/mode  (default balanced). Switch at runtime with
#      sh $MODDIR/apply.sh <all|balanced|game>
#
#      all       - every cpuset on 0-7. Max raw throughput; but background
#                  threads then compete with games/UI on the big cluster ->
#                  jank under load (this was the reported "game got slower").
#      balanced  - UI-critical groups keep 0-7 (top-app, foreground, camera,
#                  foreground_window); background/system-background/restricted
#                  go back to the little cluster 0-3. SurfaceFlinger is in
#                  top-app, so it keeps the big cores, while real background
#                  work no longer steals them.   << DEFAULT >>
#      game      - as balanced but also trims foreground to 0-3,5-6 and
#                  background to 0-1, so a fullscreen game (top-app) owns as
#                  much of the big cluster as possible.
#
# 2) GPU UNBLOCK (ROM caps Adreno 509 at 430MHz)
#    The ROM's powerhint.json sets GPUMaxFreq default to 430000000 while the
#    Artronah kernel (speed-bin 90 pwrlevels, qcom,gpu-pwrlevels-5) exposes
#    647000000 (NOM_L1) as the top OPP. Under a Vulkan game the GPU otherwise
#    sits pinned low and the frame tail jitters; lifting the ceiling keeps the
#    tail flat. We re-assert max_freq=647 here as a safety net behind the
#    vendor/etc/powerhint.json overlay (which makes the PowerHAL itself request
#    647 for EXPENSIVE_RENDERING / heavy rendering).
#    Disable with:  touch $MODDIR/nogpu
#
# The runtime re-assert loop below drives both.

MODDIR=${0%/*}
CS=/dev/cpuset
LOG=/data/local/tmp/artronah-allcores.log
APPLY="$MODDIR/apply.sh"

GPU_MAX=/sys/class/kgsl/kgsl-3d0/devfreq/max_freq
GPU_UNBLOCK=647000000
[ -f "$MODDIR/nogpu" ] && GPU_UNBLOCK=""

log() { echo "$(date '+%H:%M:%S' 2>/dev/null) $*" >> "$LOG" 2>/dev/null; }

MODE=$(cat "$MODDIR/mode" 2>/dev/null)
[ -z "$MODE" ] && MODE=balanced

gpu_apply() {
  [ -n "$GPU_UNBLOCK" ] || return 0
  [ -w "$GPU_MAX" ] || return 0
  [ "$(cat "$GPU_MAX" 2>/dev/null)" = "$GPU_UNBLOCK" ] || echo "$GPU_UNBLOCK" > "$GPU_MAX" 2>/dev/null
}

log "=== artronah-allcores start (mode=$MODE gpu=${GPU_UNBLOCK:-off}) ==="
log "before: $(for g in top-app foreground foreground_window camera-daemon system-background background restricted; do printf '%s=%s ' "$g" "$(cat $CS/$g/cpus 2>/dev/null)"; done)gpu_max=$(cat $GPU_MAX 2>/dev/null)"

i=0
while [ "$i" -lt 40 ]; do
  sh "$APPLY" >/dev/null 2>&1
  gpu_apply
  i=$((i + 1))
  sleep 3
done

log "after: $(for g in top-app foreground foreground_window camera-daemon system-background background restricted; do printf '%s=%s ' "$g" "$(cat $CS/$g/cpus 2>/dev/null)"; done)gpu_max=$(cat $GPU_MAX 2>/dev/null)"
log "=== artronah-allcores done (mode=$MODE) ==="
