#!/bin/bash
# Build the level 3 directed test programs, the same way make isa builds riscv-tests.
#   testbench/level3_tb/programs/<name>.S  ->  build/l3/progs/<name>/instr.mem, data.mem
#   usage: scripts/build_progs.sh <riscv-tests checkout>   (for test_macros.h)
# needs: riscv64-unknown-elf-gcc, python3
set -eu
RVT=${1:?path to riscv-tests checkout}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=${OUT:-$ROOT/build/l3/progs}
CC=${CC:-riscv64-unknown-elf-gcc}
OBJCOPY=${OBJCOPY:-riscv64-unknown-elf-objcopy}
n=0
for src in "$ROOT"/testbench/level3_tb/programs/*.S; do
    t=$(basename "$src" .S)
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
