#!/system/bin/sh
# artronah-gpufix installer.
#
# Single-purpose module: stop the per-app-launch SELinux denial on the Adreno
# gpu_model sysfs node. No policy is modified; the node is relabeled to the type
# the vendor policy already declares (sysfs_kgsl_gpu_model) and pinned with an
# open fd so kernfs cannot evict the inode and revert the label.
ui_print "*******************************"
ui_print " Artronah GPU model label fix"
ui_print " kgsl gpu_model: sysfs:s0 -> sysfs_kgsl_gpu_model"
ui_print " (stops per-launch avc denial + GSL fallback)"
ui_print "*******************************"

ui_print "- install: files staged, activates on reboot"
ui_print "- runtime: service.sh starts a self-healing holder daemon"
ui_print "- no SELinux policy change; removes cleanly on uninstall"
