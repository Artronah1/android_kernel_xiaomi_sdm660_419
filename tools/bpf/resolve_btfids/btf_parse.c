// SPDX-License-Identifier: (LGPL-2.1 OR BSD-2-Clause)
/*
 * Tiny local BTF reader for resolve_btfids.
 *
 * Only what resolve_btfids needs: parse the .BTF section out of an ELF
 * object (or a raw BTF blob), build the type id -> type table and offer
 * simple name lookups.  The in-tree tools/lib/bpf is unusable here
 * because its btf__new() uploads the blob to the running kernel.
 *
 * Modeled after tools/lib/bpf/btf.c and the upstream resolve_btfids.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <libelf.h>
#include <gelf.h>
#include <linux/err.h>

#include "btf.h"

#define BTF_ELF_SEC	".BTF"
#define BTF_MAGIC_RAW	0xeB9F

struct btf {
	union {
		const struct btf_header *hdr;
		const void *data;
	};
	struct btf_type **types;
	const char *strings;
	const void *nohdr_data;
	__u32 nr_types;
	__u32 types_size;
	__u32 data_size;
};

static int btf_add_type(struct btf *btf, const struct btf_type *t)
{
	if (btf->types_size - btf->nr_types < 2) {
		struct btf_type **new_types;
		__u32 new_size;

		new_size = btf->types_size ? btf->types_size * 2 : 16;
		new_types = realloc(btf->types, sizeof(*new_types) * new_size);
		if (!new_types)
			return -ENOMEM;
		if (!btf->nr_types)
			new_types[0] = NULL;
		btf->types = new_types;
		btf->types_size = new_size;
	}

	btf->types[++(btf->nr_types)] = (struct btf_type *)t;
	return 0;
}

static __u32 btf_type_size(const struct btf_type *t)
{
	__u32 kind = BTF_INFO_KIND(t->info);

	switch (kind) {
	case BTF_KIND_INT:
		return sizeof(struct btf_type) + sizeof(__u32);
	case BTF_KIND_ARRAY:
		return sizeof(struct btf_type) + sizeof(struct btf_array);
	case BTF_KIND_STRUCT:
	case BTF_KIND_UNION:
		return sizeof(struct btf_type) +
		       btf_vlen(t) * sizeof(struct btf_member);
	case BTF_KIND_ENUM:
		return sizeof(struct btf_type) +
		       btf_vlen(t) * sizeof(struct btf_enum);
	case BTF_KIND_FUNC_PROTO:
		return sizeof(struct btf_type) +
		       btf_vlen(t) * sizeof(struct btf_param);
	case BTF_KIND_VAR:
		return sizeof(struct btf_type) + sizeof(struct btf_var);
	case BTF_KIND_DATASEC:
		return sizeof(struct btf_type) +
		       btf_vlen(t) * sizeof(struct btf_var_secinfo);
	default:
		return sizeof(struct btf_type);
	}
}

static struct btf *btf_new(const void *data, __u32 size)
{
	const struct btf_header *hdr = data;
	const char *p, *types_end;
	struct btf *btf;
	int err;

	if (size < sizeof(*hdr))
		return ERR_PTR(-EINVAL);

	if (hdr->magic != BTF_MAGIC_RAW || hdr->version != BTF_VERSION)
		return ERR_PTR(-EINVAL);

	if (hdr->hdr_len + hdr->type_off + hdr->type_len > size ||
	    hdr->hdr_len + hdr->str_off + hdr->str_len > size)
		return ERR_PTR(-EINVAL);

	btf = calloc(1, sizeof(*btf));
	if (!btf)
		return ERR_PTR(-ENOMEM);

	btf->data = malloc(size);
	if (!btf->data) {
		err = -ENOMEM;
		goto err_out;
	}
	memcpy((void *)btf->data, data, size);
	btf->data_size = size;
	btf->nohdr_data = (const char *)btf->data + hdr->hdr_len;
	btf->strings    = (const char *)btf->nohdr_data + hdr->str_off;

	p         = (const char *)btf->nohdr_data + hdr->type_off;
	types_end = p + hdr->type_len;

	while (p < types_end) {
		const struct btf_type *t = (const struct btf_type *)p;
		__u32 sz = btf_type_size(t);

		if (sz < sizeof(*t) || p + sz > types_end) {
			err = -EINVAL;
			goto err_out;
		}
		err = btf_add_type(btf, t);
		if (err)
			goto err_out;
		p += sz;
	}

	return btf;

err_out:
	btf__free(btf);
	return ERR_PTR(err);
}

static struct btf *btf_parse_raw(const char *path)
{
	struct btf *btf = NULL;
	void *data = NULL;
	FILE *f = NULL;
	__u16 magic;
	long sz;
	int err = 0;

	f = fopen(path, "rb");
	if (!f) {
		err = -errno;
		goto out;
	}
	if (fread(&magic, 1, sizeof(magic), f) < sizeof(magic)) {
		err = -EIO;
		goto out;
	}
	if (magic != BTF_MAGIC_RAW) {
		err = -EPROTO;
		goto out;
	}
	if (fseek(f, 0, SEEK_END)) {
		err = -errno;
		goto out;
	}
	sz = ftell(f);
	if (sz < 0 || fseek(f, 0, SEEK_SET)) {
		err = -errno;
		goto out;
	}
	data = malloc(sz);
	if (!data) {
		err = -ENOMEM;
		goto out;
	}
	if (fread(data, 1, sz, f) < (size_t)sz) {
		err = -EIO;
		goto out;
	}

	btf = btf_new(data, sz);

out:
	free(data);
	if (f)
		fclose(f);
	return err ? ERR_PTR(err) : btf;
}

static struct btf *btf_parse_elf(const char *path)
{
	Elf_Data *btf_data = NULL;
	struct btf *btf = NULL;
	Elf_Scn *scn = NULL;
	GElf_Ehdr ehdr;
	Elf *elf = NULL;
	int fd, err = 0;

	fd = open(path, O_RDONLY);
	if (fd < 0)
		return ERR_PTR(-errno);

	elf_version(EV_CURRENT);
	elf = elf_begin(fd, ELF_C_READ_MMAP, NULL);
	if (!elf) {
		err = -EINVAL;
		goto out;
	}

	if (!gelf_getehdr(elf, &ehdr)) {
		err = -EINVAL;
		goto out;
	}

	while ((scn = elf_nextscn(elf, scn)) != NULL) {
		GElf_Shdr sh;
		const char *name;

		if (gelf_getshdr(scn, &sh) != &sh) {
			err = -EINVAL;
			goto out;
		}
		name = elf_strptr(elf, ehdr.e_shstrndx, sh.sh_name);
		if (!name) {
			err = -EINVAL;
			goto out;
		}
		if (!strcmp(name, BTF_ELF_SEC)) {
			btf_data = elf_getdata(scn, 0);
			if (!btf_data) {
				err = -EINVAL;
				goto out;
			}
			break;
		}
	}

	if (!btf_data) {
		err = -ENOENT;
		goto out;
	}

	btf = btf_new(btf_data->d_buf, btf_data->d_size);

out:
	if (elf)
		elf_end(elf);
	close(fd);

	if (err)
		return ERR_PTR(err);
	return btf;
}

struct btf *btf__parse(const char *path, struct btf_ext **btf_ext)
{
	struct btf *btf;

	if (btf_ext)
		*btf_ext = NULL;

	btf = btf_parse_raw(path);
	if (!IS_ERR(btf) || PTR_ERR(btf) != -EPROTO)
		return btf;

	return btf_parse_elf(path);
}

__u32 btf__get_nr_types(const struct btf *btf)
{
	return btf->nr_types;
}

const struct btf_type *btf__type_by_id(const struct btf *btf, __u32 id)
{
	if (id > btf->nr_types)
		return NULL;

	return btf->types[id];
}

const char *btf__name_by_offset(const struct btf *btf, __u32 offset)
{
	if (offset < btf->hdr->str_len)
		return &btf->strings[offset];

	return NULL;
}

void btf__free(struct btf *btf)
{
	if (IS_ERR_OR_NULL(btf))
		return;

	free(btf->types);
	free((void *)btf->data);
	free(btf);
}
