#!/system/bin/sh
# Overlay install: KernelSU magic-mounts the module tree, so
# system/etc/task_profiles.json overlays the real /etc/task_profiles.json
# (/etc -> /system/etc).
ui_print "*******************************"
ui_print " Artronah SF Big-Core"
ui_print " SF/RenderEngine: system-background -> top-app"
ui_print "*******************************"

if [ ! -f "$MODPATH/system/etc/task_profiles.json" ]; then
  ui_print "! task_profiles.json missing from module"
  abort "! nothing to overlay"
fi

ui_print "- task_profiles.json ready (SFMainPolicy + SFRenderEnginePolicy -> top-app)"
ui_print "- reboot to apply"
