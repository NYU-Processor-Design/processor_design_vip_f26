#!/bin/bash
# Fetch and build Spike (riscv-isa-sim) at a pinned commit, for the level 3 scoreboard.
#   usage:  scripts/build_spike.sh <commit> <source dir> <install prefix>
# needs:   git, a C++ compiler, make, dtc
#
# One change to Spike: its boot ROM moves from 0x1000 to 0x2000_0000, because
# 0x1000 is inside our instruction memory. With --pc=0 the boot ROM never runs.
set -eu
REV=${1:?commit} SRC=${2:?source dir} PREFIX=${3:?install prefix}
REPO=https://github.com/riscv-software-src/riscv-isa-sim.git

if [ ! -d "$SRC/.git" ]; then
    git init -q "$SRC"
    git -C "$SRC" fetch -q --depth 1 "$REPO" "$REV"
    git -C "$SRC" checkout -q FETCH_HEAD
    git -C "$SRC" submodule update -q --init --recursive --depth 1
fi
sed -i 's/^#define DEFAULT_RSTVEC     0x00001000$/#define DEFAULT_RSTVEC     0x20000000/' "$SRC/riscv/platform.h"
grep -q 'DEFAULT_RSTVEC     0x20000000' "$SRC/riscv/platform.h" || { echo "boot ROM patch did not apply"; exit 1; }

mkdir -p "$SRC/build" && cd "$SRC/build"
[ -f Makefile ] || ../configure -q --prefix="$PREFIX" --without-boost --without-boost-asio --without-boost-regex
make -s -j"$(nproc)"
make -s install
echo "spike installed in $PREFIX/bin"
