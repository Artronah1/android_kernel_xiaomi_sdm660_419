#!/system/bin/sh
# artronah-gpufix: holder + repair daemon.
#
# Why an open fd: /sys is kernfs. Each node's inode is created on demand and
# evicted under memory pressure; on (re)creation the label is taken from the
# policy's genfscon rules. This ROM has no genfscon rule for the kgsl gpu_model
# node, so a recreated inode comes back as the generic u:object_r:sysfs:s0 and
# the "avc: denied { read } name=\"gpu_model\"" storm returns.
#
# Holding an open fd (fd 3) pins the inode, so the one-time restorecon label
# cannot be lost. The loop is a safety net: it re-resolves the path (in case
# kgsl re-registers the node) and re-asserts the label idempotently. It is
# deliberately tiny and sleeps, so it costs nothing in this 3 GB device's
# already-tight RAM.
MODDIR=${0%/*}
PKG="u:object_r:sysfs_kgsl_gpu_model:s0"
CLASS=/sys/class/kgsl/kgsl-3d0/gpu_model
PIDF="$MODDIR/hold.pid"

echo $$ > "$PIDF" 2>/dev/null

resolve() {
  R=""
  [ -e "$CLASS" ] && R=$(readlink -f "$CLASS" 2>/dev/null)
  [ -n "$R" ] && [ -e "$R" ] || R="$CLASS"
  printf '%s' "$R"
}

relabel() {
  # restorecon is preferred (it consults the policy); chcon is the fallback.
  restorecon "$1" 2>/dev/null || chcon "$PKG" "$1" 2>/dev/null
}

REAL=$(resolve)
[ -e "$REAL" ] || exit 0

relabel "$REAL"

# pin the inode: hold fd 3 open for the lifetime of this daemon.
exec 3<"$REAL" 2>/dev/null

echo "artronah-gpufix: holding $REAL (pid $$)" > /dev/kmsg 2>/dev/null

while true; do
  NEW=$(resolve)

  if [ "$NEW" != "$REAL" ] && [ -e "$NEW" ]; then
    # node moved: drop old fd, relabel and re-pin the new inode
    exec 3<&- 2>/dev/null
    REAL="$NEW"
    relabel "$REAL"
    exec 3<"$REAL" 2>/dev/null
    echo "artronah-gpufix: re-pinned $REAL" > /dev/kmsg 2>/dev/null
  else
    # cheap idempotent re-assert (also recovers if some actor relabels it)
    relabel "$REAL"
  fi

  sleep 600
done
