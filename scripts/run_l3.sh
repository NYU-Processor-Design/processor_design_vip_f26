#!/bin/bash
# Build or run the level 3 UVM testbench on one simulator.
#   usage:  scripts/run_l3.sh build|run|regress|directed|cov
#           run:      one program (PROG)
#           regress:  every program under PROGS, then a summary
#           directed: every program under build/l3/progs, each <name> with its own test <name>_test
#           cov:      merge the functional coverage of the riscv-tests, directed and random runs (Verilator)
#   env:    SIM=verilator|xcelium|questa|vcs   TEST=riscv_test_isa   SEED=1
#           PROG=<dir with instr.mem and data.mem>   (default build/l3/isa/add, from make l3-progs)
#           PROGS=<dir of such dirs>                 (default build/l3/isa)
#           UVM_HOME=<uvm-core checkout>             (Verilator only; make uvm-core)
set -u
MODE=${1:?build or run}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SIM=${SIM:-verilator}
TEST=${TEST:-riscv_test_isa}
SEED=${SEED:-1}
PROG=${PROG:-$ROOT/build/l3/isa/add}
PROGS=${PROGS:-$ROOT/build/l3/isa}
UVM_HOME=${UVM_HOME:-$ROOT/build/tools/uvm-core}
L3=$ROOT/testbench/level3_tb
OUT=$ROOT/build/l3/$SIM
mkdir -p "$OUT"

build() {
    # files.f is relative to the repo root; an absolute copy lets every tool run inside $OUT
    awk -v r="$ROOT" 'NF { if (sub(/^\+incdir\+/, "")) print "+incdir+" r "/" $0; else print r "/" $0 }' \
        "$L3/files.f" > "$OUT/files.f"
    cd "$OUT" || exit 2
    case $SIM in
    verilator)
        if [ -x obj_dir/Vtb_top ] && [ -z "$(find "$ROOT/src" "$L3" -type f -newer obj_dir/Vtb_top)" ]; then
            echo "== verilator build up to date =="; return 0
        fi
        [ -f "$UVM_HOME/src/uvm_pkg.sv" ] || { echo "no UVM at $UVM_HOME; run make uvm-core"; exit 2; }
        verilator --binary --timing --coverage-user -j 0 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps \
            +define+UVM_NO_DPI +incdir+"$UVM_HOME/src" "$UVM_HOME/src/uvm_pkg.sv" \
            -f files.f --top-module tb_top -Mdir obj_dir ;;
    xcelium)
        xrun -elaborate -coverage U -uvm -uvmhome CDNS-IEEE-31 -timescale 1ns/1ps -f files.f -top tb_top ;;
    questa)
        qrun -optimize -uvm -uvmhome uvm-1800.2-2020.3.1 -timescale 1ns/1ps -f files.f -top tb_top -outdir qrun.out ;;
    vcs)
        vcs -full64 -sverilog -ntb_opts uvm-ieee-2020-3.1 -timescale=1ns/1ps -f files.f -top tb_top -o simv ;;
    *)  echo "unknown SIM=$SIM"; exit 2 ;;
    esac > build.log 2>&1
    rc=$?
    [ $rc -eq 0 ] || { echo "$SIM build FAILED; see $OUT/build.log"; tail -20 build.log; exit 2; }
    echo "== $SIM build done =="
}

run() {
    local prog name rc
    prog=$(cd "$1" && pwd) || return 2
    name=$(basename "$prog")
    RUN=$OUT/$TEST/$name
    mkdir -p "$RUN" || return 2
    rm -f "$RUN/coverage.dat"
    ARGS="+UVM_TESTNAME=$TEST +imem=$prog/instr.mem +dmem=$prog/data.mem"
    [ -f "$prog/spike.trace" ] && ARGS="$ARGS +spike_trace=$prog/spike.trace"
    (
        cd "$RUN" || exit 2
        case $SIM in
        verilator) "$OUT/obj_dir/Vtb_top" $ARGS +verilator+seed+$SEED ;;
        xcelium)   xrun -R -xmlibdirname "$OUT/xcelium.d" -covoverwrite $ARGS -svseed $SEED ;;
        questa)    cd "$OUT" && qrun -simulate -outdir qrun.out -top tb_top $ARGS -sv_seed $SEED ;;
        vcs)       "$OUT/simv" $ARGS +ntb_random_seed=$SEED -no_save ;;
        *)         echo "unknown SIM=$SIM"; exit 2 ;;
        esac
    ) > "$RUN/sim.log" 2>&1
    rc=$?
    # a UVM_FATAL exits 0, so the log must also say TEST PASSED
    if [ $rc -eq 0 ] && grep -q 'TEST PASSED' "$RUN/sim.log"; then
        echo "PASS  $TEST $name"
    else
        echo "FAIL  $TEST $name (exit $rc); see $RUN/sim.log"
        grep -E 'UVM_(ERROR|FATAL) .*@|TEST FAILED' "$RUN/sim.log" | head -5
        return 1
    fi
}

# every program under $1; with a second argument, each program runs with its own test
regress() {
    local pass=0 fail=0 failed="" d
    for d in "$1"/*/; do
        [ -f "$d/instr.mem" ] || continue
        [ -n "${2:-}" ] && TEST=$(basename "$d")_test
        if run "$d"; then pass=$((pass+1)); else fail=$((fail+1)); failed="$failed $(basename "$d")"; fi
    done
    echo "------------------------------"
    echo "passed: $pass   failed: $fail  $failed"
    [ $((pass+fail)) -gt 0 ] && [ $fail -eq 0 ]
}

cov() {
    local files=() d
    [ "$SIM" = verilator ] || { echo "on $SIM, each sim.log reports its covergroups (COV); merge them with the simulator's coverage tool"; exit 2; }
    for d in "$PROGS"/*/; do
        [ -f "$OUT/$TEST/$(basename "$d")/coverage.dat" ] && files+=("$OUT/$TEST/$(basename "$d")/coverage.dat")
    done
    for d in "$ROOT"/build/l3/progs/*/; do
        d=$(basename "$d")
        [ -f "$OUT/${d}_test/$d/coverage.dat" ] && files+=("$OUT/${d}_test/$d/coverage.dat")
    done
    for d in "$ROOT"/build/l3/random/*/; do
        d=$(basename "$d")
        [ -f "$OUT/random_test/$d/coverage.dat" ] && files+=("$OUT/random_test/$d/coverage.dat")
    done
    [ ${#files[@]} -gt 0 ] || { echo "no coverage under $OUT/$TEST; run regress first"; exit 2; }
    verilator_coverage --write "$OUT/coverage.dat" "${files[@]}" || exit 2
    verilator_coverage --report hier "$OUT/coverage.dat" | sed 's/__vlAnonCG_//' > "$OUT/coverage.txt"
    # each name is on one line and its numbers on the next; the per-unit section after the hierarchy repeats it
    verilator_coverage --report hier --levels 1 "$OUT/coverage.dat" | sed 's/__vlAnonCG_//' |
        awk '/^Design Unit/ { exit } $1 == "covergroup" { printf "%-22s %7s %s\n", n, $3, $4; next } { n = $1 }'
    echo "------------------------------"
    echo "holes:"
    awk '/^Design Unit/ { exit }
         $1 == "covergroup" { if ($4 == "(0/1)") { cp = n; sub(/\.[^.]*$/, "", cp)
                                if (cp != last) printf "%s  %-20s", (last == "" ? "" : "\n"), cp
                                printf " %s", substr(n, length(cp) + 2); last = cp }
                              next }
         { n = $1 }
         END { if (last != "") print "" }' "$OUT/coverage.txt"
    verilator_coverage --report summary "$OUT/coverage.dat" | grep covergroup
    echo "merged ${#files[@]} runs: $OUT/coverage.dat, full report $OUT/coverage.txt"
}

case $MODE in
build)    build ;;
run)      run "$PROG" ;;
regress)  regress "$PROGS" ;;
directed) regress "$ROOT/build/l3/progs" own ;;
cov)      cov ;;
*)        echo "usage: $0 build|run|regress|directed|cov"; exit 2 ;;
esac
