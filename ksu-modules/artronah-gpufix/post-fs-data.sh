#!/system/bin/sh
# artronah-gpufix: relabel the kgsl gpu_model node as early as possible.
#
# Background: /sys inodes get their SELinux label from genfscon rules, not from
# *_file_contexts. This ROM ships a file_contexts rule for the node but no
# genfscon rule, so the node comes up u:object_r:sysfs:s0 and every app launch
# logs "avc: denied { read } name=\"gpu_model\" comm=\"RenderThread\"" and
# AdrenoUtils falls back to the slow GSL path.
#
# The vendor policy already defines and allows the correct type
# (sysfs_kgsl_gpu_model). restorecon applies it; holding an open fd keeps the
# kernfs inode alive so the label cannot silently revert.
#
# post-fs-data runs before late_start services (and before SurfaceFlinger and
# most apps), which is the earliest sane point. The persistent repair loop is
# started from service.sh; here we just do a first pass.
MODDIR=${0%/*}
PKG="u:object_r:sysfs_kgsl_gpu_model:s0"
CLASS=/sys/class/kgsl/kgsl-3d0/gpu_model

REAL=""
[ -e "$CLASS" ] && REAL=$(readlink -f "$CLASS" 2>/dev/null)
[ -n "$REAL" ] && [ -e "$REAL" ] || REAL="$CLASS"

# first pass: relabel (restorecon -> fallback chcon)
if [ -e "$REAL" ]; then
  restorecon "$REAL" 2>/dev/null || chcon "$PKG" "$REAL" 2>/dev/null
fi

echo "artronah-gpufix: post-fs-data first pass on $REAL" > /dev/kmsg 2>/dev/null
