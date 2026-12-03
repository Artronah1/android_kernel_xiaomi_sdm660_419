# vpnhide-test — рабочее дерево ядра tulip (Redmi Note 6 Pro)

Текущая активная ветка проекта. Основа — san-kernel (`user-why-red`),
ответвление от `resukisu-v4.2.0(35115)-susfs-v2.3.0`, коммит `eef8fbd49d113`.

## Что это

- **Upstream:** `https://github.com/user-why-red/android_kernel_xiaomi_sdm660_419`
- **База:** `eef8fbd49d113`, `4.19.325`, `CONFIG_LOCALVERSION="-Artronah-San-Kernel-R1.1.108"`
- **Root (KSU):** **BakaSU** — репозиторий, ранее известный как ReSukiSU, переименован
  (`ReSukiSU/ReSukiSU` → `Baka-SU/BakaSU`, менеджер `org.bakasu.bakasu`, `linux org.bakasu.*`).
  Сабмодуль `KernelSU` закреплён на `516d3e87` (`v4.2.0-rc3-86-g516d3e87`).
- **SUSFS:** **v2.4.0** (`include/linux/susfs.h` → `SUSFS_VERSION "v2.4.0"`, inline hooks,
  `CONFIG_KSU_SUSFS=y`). Порт — коммит `a4fdab519f466` (JackA1ltman NonGKI-4.19),
  заменил слой v2.3.0.
- **VPNHide Next:** built-in kpatch-драйвер (`security/vpnhide/`, `CONFIG_VPNHIDE=y`,
  `VPNHIDE_VERSION_CODE 30001`) + `include/linux/vpnhide.h`. Userspace-компоненты
  (bridge `vpnhide-ctl`/`vpnhide-daemon`) ставятся отдельным KSU-модулем `vpnhide_kpatch`.
- **ACC-фикс:** `drivers/power/supply/qcom/smb-lib.c` — `smblib_get_prop_batt_health()`
  берёт `fv_votable` через `get_effective_result_locked()` (иначе self-deadlock под `vote_lock`).
- **Deep idle:** восстановлен (`cpuidle: lpm-levels: restore deep idle states`).
- **eBPF inbound (sing-box/AsteriskBox):** включён `CONFIG_NET_SCH_INGRESS` (tc/clsact).
- **Тюнинг VM/MGLRU/IO/GPU** запечён прямо в ядро; отдельный модуль `artronah-tune`
  (каталог `kernel-tuning/`) больше не используется и удалён из дерева.

## Тулчейн

- **Clang 23:** `~/Projects/kernels/toolchains/aosp-clang/clang-r614150`
  (`Android (16464736, based on r614150) clang version 23.0.1`).
- PATH подставляется автоматически скриптом сборки.
- Хост-кросс-компилятор `aarch64-linux-gnu-gcc` есть в системе (`/usr/bin`).
- ARM32 (`CROSS_COMPILE_ARM32=arm-linux-gnueabi-`) не обязателен при `LLVM_IAS=1`.

## Сборка

```bash
cd ~/Projects/kernels/vpnhide-test
rm -rf out/
CLANG_VERSION=clang-r614150 ./build-config/scripts/build.sh 2>&1 | tee build-$(date +%Y%m%d-%H%M).log
```

Результат: `out/arch/arm64/boot/Image.gz-dtb` и ZIP
`Artronah-San-Kernel-KSU-SUSFS-tulip-<дата>-<время>.zip` в корне дерева.
Контроль: `grep -c "make.*Error" build-*.log` → **0**.

### ⚠️ Важные отличия

1. **Defconfig — родной** `arch/arm64/configs/vendor/tulip-perf_defconfig`
   (в нём уже `CONFIG_KSU=y`, `CONFIG_KSU_SUSFS=y`, `LRU_GEN`, `SCHED_CASS`,
   `BUG_ON_DATA_CORRUPTION`, `VPNHIDE=y`). Цель `make` — **без** префикса.
2. **Наш `build-config/config/ksu.config` НЕ совместим** с этой веткой (он от
   KernelSU-Next). Родной defconfig авторитетен; фрагменты — «на будущее»,
   накатываются `USE_FRAGMENTS=1` (по умолчанию 0).
3. **SUSFS inline hooks уже наложены** в дереве (`fs/exec.c`, `fs/open.c`, ...).
4. **Грабля `rm -rf out/`:** после чистки возможна ошибка
   `../include/uapi/linux/types.h:5:10: fatal error: 'asm/types.h' file not found`
   (не сгенерировались WRAP-обёртки `out/arch/arm64/include/generated/uapi/asm/`).
   Лечение: повторный запуск `build.sh` либо
   `make -j4 O=out ARCH=arm64 LLVM=1 uapi-asm-generic`.
   Не вызывать устаревший `make -f scripts/Makefile.asm-generic` без `SRCARCH`
   (снесёт in-tree обёртки).
5. HZ=250 у этой ветки.
6. Baseband Guard в дереве нет — при необходимости ставить отдельно.
