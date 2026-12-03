# SUSFS VFS-хуки: фиксы из апстрима + связь с паникой A

> **Актуальность (обновлено).** Ниже — запись о порте **SuSFS v2.3.0**. Слой v2.3.0
> с тех пор заменён портом **SUSFS v2.4.0** (коммиты `8a083c95b0c1f` Revert v2.3.0 →
> `a4fdab519f466` port v2.4.0 → `3ad603707e6ae` inline hooks → `0ed2e11116364` defconfig
> → `237495ded4692` drop GKI fake-qstr retry). Фикс снятия fake-qstr в `fs/namei.c`
> (раздел «Что сделано», п. 2) остаётся актуальным и для v2.4.0.

## Отправная точка

Наш порт SuSFS v2.3.0 (`fs/namei.c`, `CONFIG_KSU_SUSFS_SUS_PATH`) сделан коммитом
`ae31ffa867444` **2026-09-05**, взят из GKI-варианта патча
(`50_add_susfs_in_gki-android12-5.10.patch`) и **байт-в-байт** совпадает с
апстримом simonpunk.

Апстрим в тот же период закрыл issue **#56 «Four concurrency / lifetime bugs in
the VFS hooks»** (открыт 2026-08-26, закрыт 2026-09-15/16). Четыре бага касаются
ровно наших хуков:

| # | суть | фикс | в нашем дереве |
|---|---|---|---|
| 1 | `__lookup_hash()` читает `dentry->d_inode->i_sb->s_magic` **после** `dput()` → UAF (dentry уже может быть срублен на другом CPU) | `706ae951`: кэшировать `bool is_fuse` до `dput()` | **ИСПРАВЛЕНО** |
| 2 | `do_o_path()` / `do_tmpfile()` освобождают `fake_filename`, а `nd->name` продолжает на него указывать; при `-ECHILD`/`-ESTALE` `do_filp_open()` перезапускает `path_openat()` → работа по освобождённому `struct filename` | `c67548b2`: вложенный `filename_lookup(old_dfd, fake_filename, ...)` вместо `restore_nameidata()+set_nameidata()` | **ИСПРАВЛЕНО** |
| 3 | `susfs_get_non_sus_{mnt_id,vfsmnt}_from_vfsmnt()` берут глобальный `mount_lock` на чтение двух полей → сериализация всего RCU-walk | `90838ee8`: early-return для `mnt_id < DEFAULT_KSU_MNT_ID` | не критично (перф) |
| 4 | `seq_puts()` внутри `read_seqbegin/read_seqretry` неидемпотентен → удвоение spoofed cmdline | `8d6ba34f`: копия в буфер под локом, вывод один раз | не критично (детект) |

Наш порт от 2026-09-05 **старше** этих фиксов (2026-09-15/16), поэтому баги #1 и
#2 присутствовали.

## Что сделано в дереве (fs/namei.c)

1. **`__lookup_hash()`** — `s_magic` кэшируется в `bool is_fuse` до `dput()`
   (фикс #1). Для не-FUSE (ext4/f2fs) magic читается у живого dentry.

2. **Убран GKI-приём с fake-qstr** — источник паники A. В трёх местах
   (`__lookup_hash()`, `__lookup_slow()`, `lookup_open()`) повторный
   `d_alloc_parallel(dir, &susfs_fake_qstr_name, &wq)` заменён на нативное
   4.19-поведение `dput(dentry); return ERR_PTR(-ENOENT);`. Заодно удалены
   `ND_FLAGS_LOOKUP_LAST`, обёртка `lookup_slow()` с `retry_lookup` и отладочный
   `WARN_RATELIMIT` в `d_revalidate()`. Остаётся лишь неиспользуемый
   `extern const struct qstr susfs_fake_qstr_name;` (безвредно).

3. **`do_tmpfile()` / `do_o_path()`** — вместо `path_put()+restore_nameidata()+
   set_nameidata(new fake_filename)` теперь вложенный
   `filename_lookup(old_dfd, fake_filename, flags, &fake_path, NULL)`; `nd` не
   трогается, `nd->name` остаётся валидным (фикс #2).

4. **Детектор инварианта** — в `d_revalidate()` добавлен
   `WARN_RATELIMIT(ret < 0 && d_in_lookup(dentry), ...)`. Dentry, остающийся
   in-lookup с неотрицательным кодом возврата, — прямое нарушение инварианта VFS
   (`d_wait` указывает на стековый `DECLARE_WAIT_QUEUE_HEAD_ONSTACK`), которое и
   даёт `list_add corruption` в `add_wait_queue()` из `d_wait_lookup()`.

## Связь с паникой A (dcache, build `#1`)

Трейс: `__list_add_valid ← add_wait_queue ← d_alloc_parallel+0x568 ←
__lookup_slow ← lookup_slow ← walk_component ← path_lookupat ← filename_lookup ←
user_statfs` (`SystemUIBg-2`, uid 1000).

`add_wait_queue()` в `d_alloc_parallel` — это инлайненный `d_wait_lookup()` для
УЖЕ существующего in-lookup dentry; он использует `dentry->d_wait`, который
`d_alloc_parallel` записал ранее как `wq` вызывающего
(`DECLARE_WAIT_QUEUE_HEAD_ONSTACK`). SUS_PATH-ретрай повторно вызывает
`d_alloc_parallel(dir, &susfs_fake_qstr_name, &wq)` (namei.c:1849, 1875, 3428) с
тем же стековым `wq`. Если такой dentry переживёт возврат кадра — `d_wait`
повисает на мёртвом стеке, и следующий параллельный lookup валит
`__list_add_valid`. `SystemUIBg-2` (system uid) — жертва, а не источник: гейт
`SUS_PATH` = `TIF_PROC_UMOUNTED && uid>=10000`.

Фиксы #1/#2 закрывают два конкретных UAF/lifetime-окна в этих же хуках.

## Паника B (exit_mmap UAF, build `#6`) — отдельно

`rwsem_down_write_slowpath ← unlink_file_vma ← free_pgtables ← exit_mmap ← mmput
← do_exit` (`FileObserver`), fault VA `0x4709eed078`, `pgd=0` → обход списка VMA
после освобождения таблиц страниц (UAF).

- Наши mm-коммиты `7687c83302f67` (`mm->mmap = NULL`) и `21ef4bf24934f`
  (`MMF_OOM_SKIP` recheck) — предки HEAD, применены корректно, но панику НЕ
  закрывают.
- `mm/mmap.c` и `free_pgtables()` идентичны референсу san, кроме `mm->mmap = NULL`;
  SUSFS в `mm/memory.c` — только `SUS_MAP`-хук внутри `__access_remote_vm()` (не
  вызывается при `do_exit`), поэтому SUSFS к панике B непричастен.
- Подозреваемый — гонка OOM-reaper ↔ `exit_mmap` после бэкпорта
  `process_mrelease` (`bbdfc4db1dbac`). Требует отдельного разбора.

## Сборка

`CLANG_VERSION=clang-r614150 ./build-config/scripts/build.sh`; проверка
`fs/namei.o` — компилируется без предупреждений.
