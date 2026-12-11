#!/system/bin/sh
# Overlay install. The module tree carries two overlays:
#   system/etc/task_profiles.json  -> /system/etc/task_profiles.json
#   vendor/etc/powerhint.json      -> /vendor/etc/powerhint.json
# (both /vendor and /system/etc are real dirs on this device; KernelSU
# magic-mounts the module tree over them).
ui_print "*******************************"
ui_print " Artronah All-Cores"
ui_print " cpusets (balanced default) + GPU 647MHz"
ui_print "*******************************"

if [ ! -f "$MODPATH/system/etc/task_profiles.json" ]; then
  ui_print "! system/etc/task_profiles.json missing from module"
  abort "! nothing to overlay"
fi
if [ ! -f "$MODPATH/vendor/etc/powerhint.json" ]; then
  ui_print "! vendor/etc/powerhint.json missing from module"
  abort "! nothing to overlay"
fi

ui_print "- task_profiles.json ready (SFMainPolicy + SFRenderEnginePolicy -> top-app)"
ui_print "- powerhint.json ready (GPU ceiling 430 -> 647MHz)"
ui_print "- modes: sh $MODPATH/apply.sh [all|balanced|game]  (default balanced)"
ui_print "- reboot to apply"
