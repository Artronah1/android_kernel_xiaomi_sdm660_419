# Artronah BG Process Limit

Lower the ActivityManager **cached / background process cap** on tulip (Redmi
Note 6 Pro, SDM636, 3 GB) to free RAM and reduce background churn.

## What it changes

The ROM keeps up to **64** cached (a.k.a. background) processes:

- vendor `/product/etc/build.prop` → `ro.config.sdha_apps_bg_max=64`
- platform DeviceConfig → `activity_manager/max_cached_processes=64`
- effective → `CUR_MAX_CACHED_PROCESSES=64` (and `CUR_MAX_EMPTY_PROCESSES=32`)

This module sets the DeviceConfig key so the cap becomes **8**:

```
device_config put activity_manager max_cached_processes 8
```

`ActivityManagerConstants` picks it up immediately → `CUR_MAX_CACHED_PROCESSES=8`
(`CUR_MAX_EMPTY_PROCESSES` is derived, ≈ N/2 = 4).

## Why not the Developer-options toggle

`settings put global background_process_limit 8` (the "Background process limit"
switch) does **not** move `CUR_MAX_CACHED_PROCESSES` on this ROM — verified
20.12.2026. A `persist.device_config.activity_manager.*` prop does **not** work
for this key either. The `device_config` command is the one that works, so the
module re-asserts it at `boot-completed` for ~2 minutes (vendor `post_boot`
finishes late).

## Usage

```sh
# use the saved limit (default 8)
su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh"

# set and apply a different limit
su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh 12"

# restore the ROM value (64)
su -c "sh /data/adb/modules/artronah-bg-limit/apply.sh 0"
```

- Target lives in `limit` (edit it, default `8`). Clamped to `1..64`.
- `touch /data/adb/modules/artronah-bg-limit/disable` skips the boot hook.
- Log: `/data/local/tmp/artronah-bg-limit.log`.

## Files

| file | role |
|---|---|
| `module.prop` | module metadata |
| `customize.sh` | install: seed `limit=8` |
| `boot-completed.sh` | set + re-assert the cap each boot |
| `apply.sh` | apply now, change limit, or restore |
| `uninstall.sh` | put the ROM value (64) back |

## Uninstall

`uninstall.sh` writes the ROM value **64** back (not `delete`, which would drop
to the platform default 1024).
