#!/system/bin/sh
# Artronah FSCC Off — install.
# SkyScene (QTI mem-opt v7.1) starts fscache-ctrl unconditionally on every boot,
# so there is no panel switch to turn FSCC off. This module kills it after boot
# and re-asserts, leaving the ~250-350MB it would mlock() reclaimable again.
ui_print "*******************************"
ui_print " Artronah FSCC Off"
ui_print " fscache-ctrl stays disabled"
ui_print "*******************************"
ui_print "- target process: fscache-ctrl"
ui_print "- reverts automatically after reboot if you uninstall"
ui_print "- disable without uninstalling: touch $MODPATH/disable"
