#!/system/bin/sh
# artronah-allcores — apply one cpuset layout immediately.
#
# Usage:
#   sh apply.sh              # apply current mode (from ./mode)
#   sh apply.sh balanced     # set mode + apply now
#   sh apply.sh game
#   sh apply.sh all
#
# Modes (see boot-completed.sh for the full explanation):
#   all       every cpuset on 0-7
#   balanced  top-app/foreground/camera/foreground_window = 0-7,
#             system-background/background/restricted = 0-3   (DEFAULT)
#   game      top-app/foreground_window/camera = 0-7,
#             foreground = 0-3,5-6, system-background/restricted = 0-3,
#             background = 0-1
#
# Also lifts the Adreno 509 GPU ceiling to 647 MHz. The ROM caps it at 430;
# the Artronah kernel (speed-bin 90 pwrlevels) exposes 647 (NOM_L1) as the top
# OPP, which stays flat under Vulkan. Skip with:
#   touch $MODDIR/nogpu

MODDIR=$(cd "$(dirname "$0")" && pwd)
CS=/dev/cpuset

if [ -n "$1" ]; then
  case "$1" in
    all|balanced|game) echo "$1" > "$MODDIR/mode";;
    *) echo "unknown mode: $1" >&2; exit 2;;
  esac
fi
MODE=$(cat "$MODDIR/mode" 2>/dev/null)
[ -z "$MODE" ] && MODE=balanced

case "$MODE" in
  all)      V_TO="0-7"; V_FG="0-7";     V_FGW="0-7"; V_CAM="0-7"; V_SB="0-7"; V_BG="0-7"; V_RES="0-7";;
  game)     V_TO="0-7"; V_FG="0-3,5-6"; V_FGW="0-7"; V_CAM="0-7"; V_SB="0-3"; V_BG="0-1"; V_RES="0-3";;
  balanced|*) V_TO="0-7"; V_FG="0-7";   V_FGW="0-7"; V_CAM="0-7"; V_SB="0-3"; V_BG="0-3"; V_RES="0-3";;
esac

setg() { f="$CS/$1/cpus"; [ -e "$f" ] || return; [ "$(cat "$f" 2>/dev/null)" = "$2" ] || echo "$2" > "$f" 2>/dev/null; }

setg top-app           "$V_TO"
setg foreground        "$V_FG"
setg foreground_window "$V_FGW"
setg camera-daemon     "$V_CAM"
setg system-background "$V_SB"
setg background        "$V_BG"
setg restricted        "$V_RES"

# root cpuset stays full
[ -e "$CS/cpus" ] && echo 0-7 > "$CS/cpus" 2>/dev/null

# GPU: lift the ROM's 430MHz ceiling on the Adreno 509 (kernel top OPP = 647).
# Skip when $MODDIR/nogpu exists.
GPU_MAX=/sys/class/kgsl/kgsl-3d0/devfreq/max_freq
GPU_UNBLOCK=647000000
[ -f "$MODDIR/nogpu" ] && GPU_UNBLOCK=""

echo "applied mode=$MODE:"
for g in top-app foreground foreground_window camera-daemon system-background background restricted; do
  printf '  %-20s %s\n' "$g" "$(cat $CS/$g/cpus 2>/dev/null)"
done

if [ -n "$GPU_UNBLOCK" ] && [ -w "$GPU_MAX" ]; then
  [ "$(cat "$GPU_MAX" 2>/dev/null)" = "$GPU_UNBLOCK" ] || echo "$GPU_UNBLOCK" > "$GPU_MAX" 2>/dev/null
  printf '  %-20s %s\n' "gpu/max_freq" "$(cat $GPU_MAX 2>/dev/null)"
else
  printf '  %-20s %s\n' "gpu/max_freq" "unchanged (nogpu or not writable)"
fi
