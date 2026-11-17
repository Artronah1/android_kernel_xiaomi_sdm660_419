# Artronah Tuning (bouquet) — v2.0 + ядро v2.18.0-bake-tuning

Единый модуль тюнинга вместо **SkyScene** и **dex2oat-optimize**. Заменяет их
полностью: zram, VM/MGLRU, lmkd-пропсы, dalvik-пропсы и dexopt-прогон перенесены;
бинарные демоны SkyScene (`adjshield`, `fscache-ctrl`, `inteligent_writeback`)
сознательно не переносятся.

Часть значений запечена в ядро (ветка `v2.18.0-bake-tuning`), часть добивается
рантайм-скриптом — потому что их перезаписывает вендор (`/vendor`, read-only)
уже после старта.

## Кто побеждает (last writer wins)

Все писатели — root, права (`chmod 0666→echo→0444`) обходятся. Порядок на tulip:

1. `init` (`on init`) — `init.qcom.power.rc`: page-cluster=0, schedutil up=500/down=20000.
2. post-fs-data модулей KSU — наш ранний прогон.
3. **`on property:sys.boot_completed=1`**:
   - `qcom-post-boot` (`late_start`) → `init.qcom.post_boot.sh`:
     `configure_memory_parameters` (sdm660/soc_id=345) → **swappiness=100**,
     **wsf=1**, zram 50 %, **read_ahead=128**.
   - `enable-low-power` (`init.qcom.power.rc`) → **swappiness=60, wsf=1**,
     dirty_expire=3000, dirty_bg_ratio=10.
4. `service.d` / `service.sh` модулей KSU — наш поздний прогон (**побеждает**).

`min_free_kbytes` вендор на tulip **не пишет** (только msm7627a/msm8660).

## Что запечено в ядро (переживает перезагрузку, не зависит от модуля)

| Параметр | Значение | Файл |
|---|---|---|
| swappiness | 100 | `mm/vmscan.c` |
| watermark_scale_factor | 15 | `mm/page_alloc.c` |
| min_free_kbytes | 8192 | `mm/page_alloc.c` |
| dirty_ratio | 20 | `mm/page-writeback.c` |
| dirty_writeback_centisecs | 600 | `mm/page-writeback.c` |
| page-cluster | 3 | `mm/swap.c` |
| vfs_cache_pressure | 120 | `fs/dcache.c` |
| ksm run / sleep_ms | 0 / 40 | `mm/ksm.c` |
| adrenoboost | 1 | `governor_msm_adreno_tz.c` |
| eMMC read_ahead_kb | 256 | `mmc/core/queue.c` |
| TCP notsent_lowat | 131072 | `net/ipv4/tcp_ipv4.c` |
| TCP mtu_probing | 1 | `net/ipv4/tcp_ipv4.c` |
| somaxconn | 1024 | `include/linux/socket.h` |
| I/O scheduler | kyber (дефолт) | `tulip-perf_defconfig` |
| default_qdisc | fq | `tulip-perf_defconfig` |

Из этого вендор перебивает на boot_completed: swappiness, wsf, page-cluster,
read_ahead — их повторно ставит `service.sh` (поздний писатель).

**schedutil down_rate_limit_us запечь нельзя** — его пишет
`/vendor/etc/init/hw/init.qcom.power.rc` (up=500/down=20000) уже после init;
ставим рантаймом (10000).

## Состав модуля

```
artronah-tune/
├── module.prop            id=artronah-tune v2.0
├── system.prop            ro.lmk.* + dalvik + dex2oat/pm dexopt (перенос)
├── post-fs-data.sh        ранний прогон:  sh script/tune.sh early
├── service.sh             ждёт boot_completed → sleep 20 → tune.sh lazy
│                          + фоновой one-shot script/dexopt.sh
├── script/tune.sh         zram + VM/MGLRU/KSM/IO/f2fs/power/GPU/sched/NET/lmkd
├── script/dexopt.sh       one-shot pm compile (флаг /data/adb/artronah-tune.dexopt.done)
└── uninstall.sh           откат к стоку (дальше — дефолты ядра)
```

`tune.sh lazy` (после `boot_completed` + 20 с) — приоритетный писатель,
переигрывает вендор. `early` — чтобы значения были верны уже после post-fs-data.

### zram
3 ГиБ, zstd, `swapon -p 32758`. Пересоздаётся только при неверной геометрии
(повторный прогон — no-op). Не резерв: zram хранит только реально сжатые страницы
(наблюдаемое сжатие zstd ~4.3×), поэтому 3 ГиБ окна на 3 ГБ RAM — запас для
многозадачности, а не занятая память. Большее окно = приложения получают бюджет,
который не выедают, и реклейм начинает выбирать жертв вместо общих стопоров.
Вендорский `configure_zram_parameters` при активном zram получает EBUSY, наш
создаётся после него.

### Портируемое из SkyScene (проверено на этом ядре)
| Параметр | Значение | Примечание |
|---|---|---|
| lru_gen/enabled | Y | 0444, пишем через rw |
| lru_gen/min_ttl_ms | 2000 | у SkyScene было 0; у нас цель Artronah |
| swap/vma_ra_enabled | true | 0444, пишем через rw |
| compaction_proactiveness | 0 | |
| compact_unevictable_allowed | 0 | |
| dirty_background_ratio / dirty_expire_centisecs | 10 / 3000 | |
| extra_free_kbytes / stat_interval / block_dump | 0 / 30 / 0 | |
| legacy_va_layout / laptop_mode | 0 / 0 | |
| oom_kill_allocating_task / panic_on_oom / oom_dump_tasks | 1 / 0 / 0 | |
| f2fs cp_interval | 6000 | `/data` = mmcblk0p64 |
| mem_sleep / pm_freeze_timeout | deep / 1000 | suspend-to-RAM |
| kswapd/oom_reaper/kcompactd affinity | `ff` + nice -2 | 2-кластерная топология → `ff` |
| lmkd device_config | swap_compression_ratio=5, thrashing_limit_critical=85, max_cached_processes=64, pin_camera=false | |
| lmkd props | thrashing_limit=85 (было 70), swap_free_low_percentage=1 (было 2) | задаются в `system.prop` до старта lmkd |

### Не переносится
`adjshield`, `fscache-ctrl` (fscc-пиннинг jar/so), `inteligent_writeback`
(writeback в ядре нет: `CONFIG_ZRAM_WRITEBACK` не собран) — бинарные демоны
SkyScene, исходников нет.

### dex2oat-optimize (перенесён)
Оригинал `rakarmp @Zyarexx` — обфусцированный лаунчер; состав команд восстановлен
через `strace`. Наш `script/dexopt.sh` делает то же самое, но **один раз** (флаг
`/data/adb/artronah-tune.dexopt.done`), а не каждую загрузку:
`cmd package compile -m speed-profile -a` → `reconcile-secondary-dex-files -a` →
`... --secondary-dex -a` → `... --compile-layouts -a`.
Его пропсы перенесены в `system.prop` (строки «dex2oat-optimize overrides»).
**При конфликте пропсов побеждает dex2oat-optimize**:

| проп | SkyScene было | dex2oat-optimize (итог) |
|---|---|---|
| `dalvik.vm.systemservercompilerfilter` | speed-profile | **speed** |
| `pm.dexopt.bg-dexopt` | speed | **verify** |
| `pm.dexopt.install` | speed-profile | **speed** |
| `pm.dexopt.boot` | speed-profile | **verify** |
| `pm.dexopt.first-boot` | speed-profile | **quicken** |
| `pm.dexopt.forced-dexopt` | — | **everything** |
| `dalvik.vm.check-dex-sum` / `checkjni` / `verify-bytecode` | — | **false** |
| `dalvik.vm.lockprof.threshold` | 500 | **250** |
| `dalvik.vm.jmiopts` | — | **forcecopy** |
| `dalvik.gc.type` | — | **precise** |
| `dalvik.vm.usejitprofiles` | — | **true** |
| `persist.bg.dexopt.enable` | — | **false** |


### Отсутствует в этом ядре (пропущено, не ошибка)
`CONFIG_TRANSPARENT_HUGEPAGE`, `CONFIG_PROCESS_RECLAIM`, `VMPRESSURE`,
`CONFIG_F2FS_IOSTAT`, `want_old_faultaround_pte`, `reap_mem_on_sigkill`,
`watermark_boost_factor` — узлов нет, `w()` их тихо пропускает.

### Конфликты, которые решает модуль (цель Artronah побеждает SkyScene)
swappiness 100 vs 60 · wsf 15 vs 1 · min_free 8192 vs 5792 · dirty_ratio 20 vs 30 ·
dirty_writeback 600 vs 0 · page-cluster 3 vs 0 · min_ttl 2000 vs 0 ·
read_ahead 256 vs 512/128 · nr_requests 128 vs 256 · scheduler kyber vs bfq.

## Установка
1. Прошить ядро из ветки `v2.18.0-bake-tuning` (`Image.gz-dtb` / ZIP).
2. Удалить SkyScene (`/data/adb/modules/scenethesky` → создать `remove` или снести).
3. Почистить `02-lmkd-tweak.sh`: убрать строки, конфликтующие с модулем
   (swappiness=60; форс min_ttl_ms=2000 — теперь это делает `tune.sh`), либо
   удалить файл целиком.
4. Установить `artronah-tune-v2.0.zip` через KernelSU/менеджер.
5. Перезагрузка.
