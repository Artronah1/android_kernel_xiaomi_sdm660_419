#!/system/bin/sh
# Artronah FSCC Off — uninstall.
# Nothing to undo: the module only kills fscache-ctrl at boot. Once removed,
# SkyScene starts FSCC again on the next boot as usual.
echo "artronah-fscc-off: removed (SkyScene will start fscache-ctrl again on next boot)"
true
