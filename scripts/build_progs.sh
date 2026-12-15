#!/bin/bash
# Build test programs into the memory images the level 3 testbench loads.
#   $SRC/<name>.S  ->  $OUT/<name>/<name>.elf, instr.mem, data.mem
#   usage: scripts/build_progs.sh <riscv-tests checkout>   (for test_macros.h)
#   env:   SRC (default testbench/level3_tb/programs), OUT (default build/l3/progs), SKIP (names to leave out)
# needs: riscv64-unknown-elf-gcc, python3
set -eu
RVT=${1:?path to riscv-tests checkout}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SRC=${SRC:-$ROOT/testbench/level3_tb/programs}
OUT=${OUT:-$ROOT/build/l3/progs}
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
n=0
for src in "$SRC"/*.S; do
    t=$(basename "$src" .S)
    case " ${SKIP:-} " in *" $t "*) continue;; esac
    d=$OUT/$t
    mkdir -p "$d"
    $CC -march=rv32i -mabi=ilp32 -mno-relax -mcmodel=medany -static -nostdlib -nostartfiles \
        -I"$ROOT/sw" -I"$RVT/isa/macros/scalar" -T"$ROOT/sw/link.ld" "$src" -o "$d/$t.elf"
    $OBJCOPY -O binary -j .text "$d/$t.elf" "$d/imem.bin"
    $OBJCOPY -O binary -j .data -j .rodata "$d/$t.elf" "$d/dmem.bin"
    python3 "$ROOT/sw/bin2mem.py" "$d/imem.bin" "$d/instr.mem"
    python3 "$ROOT/sw/bin2mem.py" "$d/dmem.bin" "$d/data.mem"
    n=$((n + 1))
done
echo "programs: $n built in $OUT"
