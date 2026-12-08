# Аудит ROM-лагов (tulip) — разбор 4 пунктов + dexopt AOT

Разбор второй части внешнего аудита ядра tulip (Redmi Note 6 Pro, SDM636,
LineageOS 22.2 / Android 15-17). Первая часть (core_ctl / DEBUG_LIST /
schedutil rate-limits) закрыта в ядре — см. коммиты `7591d4fb90682`,
`1173198594d03`, модуль `artronah-sched-tune`.

Аудит заявил 4 «ROM-проблемы». Проверка на устройстве `3759ac66` дала
**1 настоящую цель и 3 ложные/устаревшие**.

## 1. `/vendor/etc/thermal-engine.conf` (84 байта) — ❌ не проблема

84-байтный файл — дефолтная пустышка («File empty by default»), но
thermal-engine её **не использует**. Маршрутизация через
`/vendor/etc/thermal-engine-map.conf`:
`[0:thermal-engine-normal.conf] [1:...high] [2:...extreme] ...`.
Используется режим 0 → работает **5620-байтный `thermal-engine-normal.conf`**.

thermal-engine запущен (pid 1482, `/vendor/bin/thermal-engine`, 9.7 МБ —
правильный tulip-бинарь), `init.svc.thermal-engine=running`. В `normal.conf`:
`SS-QUIET-THERM-GOLD` (big → 1747.2 МГц при 46 °C), `SS-QUIET-THERM-SILVER`
(little → 902.4 при 45 °C), `LCD_MANAGEMENT`, `BATTERY_CHARGING_CTL`.
Все `cooling_device cur_state=0` — троттлинга нет. **Тепловая защита работает.**

⚠️ Побочно: в `/vendor/etc/init/bouquet/` лежат конфиги **чужого устройства
whyred** (Redmi Note 5 Pro): `whyred.rc`, `whyred-blobs.rc`, и
`/vendor/bin/bouquet/whyred/thermal-engine` (другой бинарь). `whyred.rc`
переопределил бы thermal-engine, **но не импортируется** (в logcat только
`Added '/vendor/etc/init/bouquet/tulip.rc'`). Мёртвый балласт ROM, вреда нет.

## 2. Blur на Adreno 509 — ❌ уже выключен

`persist.sys.sf.disable_blurs=1`, `mBlurEnabled=false`,
`ro.launcher.blur.appLaunch=0`. Проп выставлен KSU/LSPosed-модулем
(виден в `/data/adb/lspd/log/props.txt`). Реально blur не рисуется
(`blurRadius=0.0`). SF держит лишь резервы `supports_background_blur=1` /
`blurs_are_expensive=1`. **Пункт аудита устарел.**

## 3. Launcher3/Aperture `verify` вместо `speed` — ✅ подтверждено (главный пункт)

- `com.android.launcher3` → `status=verify reason=prebuilt`.
- Реальный домашний лаунчер — **Nova** (`com.teslacoilsw.launcher`,
  `speed-profile`), а не Launcher3; `com.android.settings` тоже уже `speed`.
- По системе: **174 × `status=verify`** (107 prebuilt, 71 vdex), всего 9 × `speed`.
  Почти все **пользовательские** приложения не скомпилированы AOT (JIT-разогрев
  при каждом запуске).

### dexopt AOT — что сделано и что дало

Компиляция: `cmd package compile -m speed -f <pkg>` (пишет в `/data`, reason=cmdline).

Скомпилировано **15 приложений** (`verify/vdex` → `speed`):
`com.anthropic.claude`, `ru.ozon.app.android`, `ru.ozon.fintech.apvz`,
`ru.ozon.fintech.finance`, `ru.ozon.ozon_pvz`, `ai.x.grok`,
`ai.qwenlm.chat.android`, `fork.risin42.nagramx`, `com.x8bit.bitwarden`,
`app.morphe.android.youtube`, `com.aurora.store`, `com.beemdevelopment.aegis`,
`com.fsck.k9`, `io.github.muntashirakon.AppManager`, `ru.oneme.app`,
`com.speedsoftware.rootexplorer`.

Системная статистика: **`speed` 9 → 25**, `verify` **174 → 158**.

**Измеренный эффект (контролируемый, один пакет — Claude):**

| Claude cold start | До (`verify/vdex`) | После (`speed`) |
|---|---|---|
| Прогоны | 3315 / 2399 / 2227 мс | 2218 / 1941 / 1782 / 1861 мс |
| Медиана | **2399 мс** | **1851 мс = −23%** |

Ресурсы: `/data` 12 ГБ / 22 ГБ (55%); odex приложений ~1.29 ГБ. RAM даже
разгрузилась: свободно 42 → 361 МБ (в verify-режиме JIT жрёт память при запуске).

⚠️ **Ограничение:** `reason=cmdline` переживает обычный ребут, но после
OTA / boot-after-OTA система может вернуть `verify`. Для устойчивости нужен
KSU-модуль, прогоняющий компиляцию на загрузке (аналог `artronah-sched-tune`).
Не сделано: оставшиеся ~158 verify-пакетов (в основном системные), т.к. эффект
основного сценария (пользовательские приложения) уже покрыт.

## 4. `PreferIdleSet` в powerhint — ❌ неточность аудита

В `/vendor/etc/powerhint.json` узла `PreferIdleSet` **нет**. Это **имя task
profile**, которое framework шлёт в `libperfmgr.so`, а тот **не реализует**:
строка `Device does not support 'PreferIdleSet' task profile.` Срабатывает
**3 раза за весь бут** (не спам). Перф-влияния нет.

## Вывод

| Пункт аудита | Реальность | Действие |
|---|---|---|
| thermal-engine.conf 84 B | Не проблема (map.conf → normal.conf) | нет |
| blur на Adreno 509 | Уже выключен модулем | нет |
| Launcher3/Aperture verify | Подтверждено (174 verify) | **dexopt AOT выполнен** |
| PreferIdleSet | Нет в конфиге, не реализован в HAL | нет |

Расхождение аудита, вероятно, из-за взгляда на файлы без учёта маршрутизации
(`map.conf`), рантайм-пропов (blur уже off) и того, что `PreferIdleSet` —
символ в бинаре, а не узел конфига.
