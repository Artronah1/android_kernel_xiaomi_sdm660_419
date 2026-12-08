// SPDX-License-Identifier: GPL-2.0-only
/*
 * Sysfs-ABI для vendor power HAL при выключенном CONFIG_SCHED_WALT.
 *
 * init/Kconfig молча сбрасывает CONFIG_SCHED_CORE_CTL (->
 * "depends on SMP && SCHED_WALT"), хотя tulip-perf_defconfig содержит
 * SCHED_CORE_CTL=y; kernel/sched/Makefile тогда не собирает core_ctl.o.
 * Из-за этого /vendor/etc/powerhint.json (узел BigCoreCtlMinCpus) и
 * init.qcom.post_boot.sh (~строка 2053) пишут в несуществующий узел
 * /sys/devices/system/cpu/cpu4/core_ctl/min_cpus и libperfmgr льёт
 * "Failed to write to node ... fd: -1" каждые ~500 мс.
 *
 * Политика: все big-ядра онлайн, хинты принимаем и игнорируем.
 * Ни sched_isolate_cpu(), ни kthread, ни WALT-статистик — планировщик
 * не затрагивается. Это sysfs-половина уже существующего паттерна
 * (см. inline-стабы в include/linux/sched/core_ctl.h для !SCHED_CORE_CTL).
 */
#define pr_fmt(fmt) "core_ctl: " fmt

#include <linux/init.h>
#include <linux/cpu.h>
#include <linux/kobject.h>
#include <linux/sysfs.h>
#include <linux/kernel.h>

static unsigned int cc_min_cpus = 4;
static unsigned int cc_max_cpus = 4;

static ssize_t min_cpus_show(struct kobject *kobj,
			     struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%u\n", cc_min_cpus);
}

/*
 * КЛЮЧЕВОЕ: всегда возвращаем count, никогда -EINVAL/-EIO. Иначе
 * libperfmgr снова начнёт "Failed to write to node ... fd: -1".
 * Принимаем "4", "2", "2\n" и даже мусор.
 */
static ssize_t min_cpus_store(struct kobject *kobj,
			      struct kobj_attribute *attr,
			      const char *buf, size_t count)
{
	unsigned int val;

	if (kstrtouint(buf, 10, &val) == 0)
		cc_min_cpus = val;
	return count;
}

static ssize_t max_cpus_show(struct kobject *kobj,
			     struct kobj_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "%u\n", cc_max_cpus);
}

static ssize_t max_cpus_store(struct kobject *kobj,
			      struct kobj_attribute *attr,
			      const char *buf, size_t count)
{
	unsigned int val;

	if (kstrtouint(buf, 10, &val) == 0)
		cc_max_cpus = val;
	return count;
}

/* 0664 = максимум без WARN из fs/sysfs/group.c */
static struct kobj_attribute cc_min_attr =
	__ATTR(min_cpus, 0664, min_cpus_show, min_cpus_store);
static struct kobj_attribute cc_max_attr =
	__ATTR(max_cpus, 0664, max_cpus_show, max_cpus_store);

static struct attribute *cc_attrs[] = {
	&cc_min_attr.attr,
	&cc_max_attr.attr,
	NULL,
};

static const struct attribute_group cc_group = { .attrs = cc_attrs };

static int __init core_ctl_stub_init(void)
{
	struct device *dev;
	struct kobject *kobj;
	int ret;

	/* HAL и post_boot.sh пишут только в cpu4 (big-кластер SDM636). */
	dev = get_cpu_device(4);
	if (!dev)
		return -ENODEV;

	/*
	 * late_initcall, как original core_ctl.c: узел создаётся до
	 * старта init (late-fs) и до наложения KSU-оверлея, поэтому
	 * гонка, из-за которой HAL читал стоковый конфиг, исчезает.
	 */
	kobj = kobject_create_and_add("core_ctl", &dev->kobj);
	if (!kobj)
		return -ENOMEM;

	ret = sysfs_create_group(kobj, &cc_group);
	if (ret) {
		kobject_put(kobj);
		return ret;
	}

	pr_info("stub: cpu4/core_ctl/{min,max}_cpus = no-op (WALT off)\n");
	return 0;
}
late_initcall(core_ctl_stub_init);
