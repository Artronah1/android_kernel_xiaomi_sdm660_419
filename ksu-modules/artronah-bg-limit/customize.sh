#!/system/bin/sh
# Artronah BG Process Limit — install.
# Default install: cap cached processes at 8. Override with a local file:
#   echo 12 > /data/adb/artronah-bg-limit.conf   and reinstall,
# or just run apply.sh N after install.
ui_print "*******************************"
ui_print " Artronah BG Process Limit"
ui_print " cached/background apps cap"
ui_print "*******************************"

# Seed the target limit (default 8) unless the user already picked one.
if [ ! -f "$MODPATH/limit" ]; then
  echo 8 > "$MODPATH/limit"
fi
ui_print "- target cached-process limit: $(cat "$MODPATH/limit")"
ui_print "- change at runtime: sh $MODPATH/apply.sh [N]"
ui_print "- reboot to apply"
