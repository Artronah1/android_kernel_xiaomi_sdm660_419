# SPDX-License-Identifier: GPL-2.0
# Host tool: fill in the .BTF_ids section placeholders in vmlinux.
#
# Deliberately self-contained (plain host build, no tools/build machinery,
# no libbpf): this tree's tools/lib/bpf is 4.19 era and its btf__new()
# uploads BTF to the running kernel, so the BTF reader lives in btf_parse.c.

# Always derive the tree root from this Makefile's own location.  The kernel
# invokes us with -C and a relative srctree, which would make relative source
# references below resolve against the wrong directory.
topdir := $(abspath $(CURDIR)/../../..)
OUTPUT   ?= $(CURDIR)/

HOSTCC   ?= gcc
HOSTLD   ?= ld
HOSTCFLAGS ?= -O2 -g -Wall
HOSTLDFLAGS ?=

CFLAGS  := $(HOSTCFLAGS) \
	   -I$(topdir)/tools/include \
	   -I$(topdir)/tools/include/uapi \
	   -I$(topdir)/tools/bpf/resolve_btfids
LDFLAGS := $(HOSTLDFLAGS)
LIBS    := -lelf -lz

objs := $(OUTPUT)main.o $(OUTPUT)btf_parse.o $(OUTPUT)rbtree.o $(OUTPUT)zalloc.o
bin  := $(OUTPUT)resolve_btfids

all: $(bin)

$(OUTPUT)main.o: main.c btf.h
$(OUTPUT)btf_parse.o: btf_parse.c btf.h
$(OUTPUT)zalloc.o: zalloc.c

$(OUTPUT)%.o: %.c
	$(HOSTCC) $(CFLAGS) -c -o $@ $<

$(OUTPUT)rbtree.o: $(topdir)/tools/lib/rbtree.c
	$(HOSTCC) $(CFLAGS) -c -o $@ $<

$(bin): $(objs)
	$(HOSTCC) $(LDFLAGS) -o $@ $(objs) $(LIBS)

clean:
	rm -f $(OUTPUT)main.o $(OUTPUT)btf_parse.o $(OUTPUT)rbtree.o \
	      $(OUTPUT)zalloc.o $(bin)

.PHONY: all clean
