#!/system/bin/sh
# Overlay install: KernelSU copies the module tree verbatim (no SKIPUNZIP),
# so system/vendor/etc/powerhint.json lands in the module. The KernelSU
# installer's handle_partition() then moves it to $MODPATH/vendor (because
# /system/vendor is a symlink on this device) so the magic mount overlays
# the real /vendor/etc/powerhint.json.
ui_print "*******************************"
ui_print " Artronah PowerHint Fix"
ui_print " drop BigCoreCtlMinCpus (no WALT)"
ui_print "*******************************"

# Sanity check: warn if the vendored file did not survive extraction.
if [ ! -f "$MODPATH/vendor/etc/powerhint.json" ] && \
   [ ! -f "$MODPATH/system/vendor/etc/powerhint.json" ]; then
  ui_print "! powerhint.json missing from module"
  abort "! nothing to overlay"
fi

ui_print "- powerhint.json ready (BigCoreCtlMinCpus removed)"
ui_print "- reboot to apply"
