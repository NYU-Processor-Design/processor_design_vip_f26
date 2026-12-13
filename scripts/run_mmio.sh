#!/bin/bash
# Build or run the MMIO subsystem UVM testbench on one simulator.
#   usage:  scripts/run_mmio.sh build|run|regress
#           run:      one test (TEST)
#           regress:  every test, then a summary
#   env:    SIM=verilator|xcelium|questa|vcs   TEST=mmio_reset_test   SEED=1
#           UVM_HOME=<uvm-core checkout>       (Verilator only; make uvm-core)
set -u
MODE=${1:?build, run or regress}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
SIM=${SIM:-verilator}
TEST=${TEST:-mmio_reset_test}
SEED=${SEED:-1}
UVM_HOME=${UVM_HOME:-$ROOT/build/tools/uvm-core}
TB=$ROOT/testbench/mmio_tb
OUT=$ROOT/build/mmio/$SIM
TESTS="mmio_smoke_test mmio_reset_test mmio_bit_bash_test mmio_isolation_test mmio_decode_test mmio_periph_test"
mkdir -p "$OUT"

build() {
    # files.f is relative to the repo root; an absolute copy lets every tool run inside $OUT
    awk -v r="$ROOT" 'NF { if (sub(/^\+incdir\+/, "")) print "+incdir+" r "/" $0; else print r "/" $0 }' \
        "$TB/files.f" > "$OUT/files.f"
    cd "$OUT" || exit 2
    case $SIM in
    verilator)
        if [ -x obj_dir/Vtb_top ] && [ -z "$(find "$ROOT/fpro" "$TB" -type f -newer obj_dir/Vtb_top)" ]; then
            echo "== verilator build up to date =="; return 0
        fi
        [ -f "$UVM_HOME/src/uvm_pkg.sv" ] || { echo "no UVM at $UVM_HOME; run make uvm-core"; exit 2; }
        verilator --binary --timing -j 4 -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps \
            +define+UVM_NO_DPI +incdir+"$UVM_HOME/src" "$UVM_HOME/src/uvm_pkg.sv" \
            -f files.f --top-module tb_top -Mdir obj_dir ;;
    xcelium)
        xrun -elaborate -uvm -uvmhome CDNS-IEEE-31 -timescale 1ns/1ps -f files.f -top tb_top ;;
    questa)
        qrun -optimize -uvm -uvmhome uvm-1800.2-2020.3.1 -timescale 1ns/1ps -f files.f -top tb_top -outdir qrun.out ;;
    vcs)
        vcs -full64 -sverilog -ntb_opts uvm-ieee-2020-3.1 -timescale=1ns/1ps -f files.f -top tb_top -o simv ;;
    *)  echo "unknown SIM=$SIM"; exit 2 ;;
    esac > build.log 2>&1 || { tail -30 build.log; echo "build failed; see $OUT/build.log"; exit 1; }
    echo "== $SIM build done =="
}

run() {
    local rc RUN=$OUT/$TEST
    mkdir -p "$RUN" || return 2
    ARGS="+UVM_TESTNAME=$TEST"
    (
        cd "$RUN" || exit 2
        case $SIM in
        verilator) "$OUT/obj_dir/Vtb_top" $ARGS +verilator+seed+$SEED ;;
        xcelium)   xrun -R -xmlibdirname "$OUT/xcelium.d" $ARGS -svseed $SEED ;;
        questa)    cd "$OUT" && qrun -simulate -outdir qrun.out -top tb_top $ARGS -sv_seed $SEED ;;
        vcs)       "$OUT/simv" $ARGS +ntb_random_seed=$SEED -no_save ;;
        *)         echo "unknown SIM=$SIM"; exit 2 ;;
        esac
    ) > "$RUN/sim.log" 2>&1
    rc=$?
    # a UVM_FATAL exits 0, so the log must also say TEST PASSED
    if [ $rc -eq 0 ] && grep -q 'TEST PASSED' "$RUN/sim.log"; then
        echo "PASS  $TEST"
    else
        echo "FAIL  $TEST (exit $rc); see $RUN/sim.log"
        grep -E 'UVM_(ERROR|FATAL) .*@|TEST FAILED' "$RUN/sim.log" | head -5
        return 1
    fi
}

regress() {
    local pass=0 fail=0 failed="" t
    for t in $TESTS; do
        TEST=$t
        if run; then pass=$((pass+1)); else fail=$((fail+1)); failed="$failed $t"; fi
    done
    echo "------------------------------"
    echo "passed: $pass   failed: $fail  $failed"
    [ $fail -eq 0 ]
}

case $MODE in
build)   build ;;
run)     run ;;
regress) regress ;;
*)       echo "unknown mode $MODE"; exit 2 ;;
esac
