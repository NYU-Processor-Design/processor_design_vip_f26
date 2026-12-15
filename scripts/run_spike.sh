#!/bin/bash
# Run Spike on each program and write the expected trace for the level 3
# scoreboard next to it, as spike.trace.
#   usage:  scripts/run_spike.sh [program dir ...]   (default: every dir in build/l3/isa)
#           each dir holds <name>.elf, as written by scripts/build_progs.sh
#   env:    SPIKE=<spike binary> (default build/tools/spike/bin/spike, from make spike)
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SPIKE=${SPIKE:-$ROOT/build/tools/spike/bin/spike}
DTB=$ROOT/build/l3/core.dtb
[ -x "$SPIKE" ] || { echo "no spike at $SPIKE; run make spike"; exit 2; }
mkdir -p "$(dirname "$DTB")" && dtc -q -I dts -O dtb -o "$DTB" "$ROOT/testbench/level3_tb/spike/core.dts" || exit 2

# our memory map: instruction memory, data RAM, I/O. --pc=0 starts at our
# reset vector and skips Spike's boot ROM; --no-dm removes the debug module at 0x0.
OPTS="--isa=rv32i --no-dm --dtb=$DTB --pc=0 --log-commits --instructions=200000
      -m0x0:0x8000,0x10000000:0x4000,0xC0000000:0x1000"

[ $# -gt 0 ] || set -- "$ROOT"/build/l3/isa/*/
ok=0; bad=0
for d in "$@"; do
    d=${d%/}; name=$(basename "$d"); elf=$d/$name.elf
    [ -f "$elf" ] || continue
    # spike logs to stderr; the converter stops reading at the verdict
    if "$SPIKE" $OPTS "$elf" 2>&1 >/dev/null | python3 "$ROOT/scripts/spike_trace.py" > "$d/spike.trace"; then
        ok=$((ok+1))
    else
        echo "spike: $name has no verdict in its first 200000 instructions"; bad=$((bad+1))
    fi
done
echo "spike traces: $ok written, $bad without a verdict"
[ $bad -eq 0 ]
