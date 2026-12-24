# artronah-fscc-off

Keeps **FSCC** (`fscache-ctrl`, SkyScene's File System Cache Control) disabled.

## Why

FSCC `mlock()`s ~250–350 MB of hot system files (`framework.jar`, `services.jar`,
`ext.jar`, `telephony-common.jar`, several `.so`, apex java libs,
`libGLESv2_adreno.so`) into RAM as **Unevictable** — the kernel can never reclaim
or swap them. On a 2.8 GB device that is ~12% of RAM permanently taken from apps;
when memory runs low, lmkd kills apps instead of evicting those pinned pages.

Measured (tulip, 20.12.2026):
| | with FSCC | FSCC killed |
|---|---|---|
| Mlocked | 347608 kB | 284692 kB (**−63 MB**) |
| MemAvailable | 739 MB | 817 MB (**+78 MB**) |

Multitask probe (same 4 apps): 3/4 survived with FSCC, **4/4** without.

## Why a module and not a panel switch

SkyScene's `script/mem_opt_main.sh` runs `fscc_stop; fscc_start` **unconditionally**
in its `late_start` `service.sh` — there is no FSCC toggle in
`/sdcard/Android/panel_memcfg.txt`. Patching SkyScene would be overwritten on its
next update. This module's `boot-completed.sh` (runs after `late_start`) kills
`fscache-ctrl` and re-asserts for ~2 min.

## Config

- `touch /data/adb/modules/artronah-fscc-off/disable` — skip (leave FSCC running).

## Trade-off

Without FSCC, cold app launches (and first frame of heavy games) may be slightly
slower, since the hot files are no longer guaranteed resident.

## Revert

Uninstall the module (or `touch disable`). FSCC runs again on the next boot.
