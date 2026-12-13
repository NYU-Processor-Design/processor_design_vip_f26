#!/bin/bash
# Build or run a UVM testbench on one simulator.
#   usage:  scripts/run_uvm.sh l3|mmio build|run|regress|directed|cov
#           build:    compile; the RTL comes from sw/hdl_files.sh, the testbench from its files.f
#           run:      one test (TEST); for l3 on one program (PROG)
#           regress:  l3: every program under PROGS with TEST; mmio: every test
#           directed: l3: every program under build/l3/progs, each <name> with its own test <name>_test
#           cov:      l3: merge the functional coverage of the riscv-tests, directed and random runs (Verilator)
#   env:    SIM=verilator|xcelium|questa|vcs   TEST   SEED=1   JOBS=4 (Verilator build threads)
#           PLUSARGS=<extra plusargs for every run>, e.g. +verbosity=HIGH
#           PROG=<dir with instr.mem and data.mem>   (l3; default build/l3/isa/add, from make l3-progs)
#           PROGS=<dir of such dirs>                 (l3; default build/l3/isa)
#           UVM_HOME=<uvm-core checkout>             (Verilator only; make uvm-core)
set -u
NAME=${1:?l3 or mmio}
MODE=${2:?build, run, regress, directed or cov}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/sw/hdl_files.sh"
SIM=${SIM:-verilator}
SEED=${SEED:-1}
JOBS=${JOBS:-4}
PROG=${PROG:-$ROOT/build/l3/isa/add}
PROGS=${PROGS:-$ROOT/build/l3/isa}
UVM_HOME=${UVM_HOME:-$ROOT/build/tools/uvm-core}
case $NAME in
l3)   TB=$ROOT/testbench/level3_tb; RTL=("${RTL_SRCS[@]}");  TEST=${TEST:-riscv_test_isa}; COV=1 ;;
mmio) TB=$ROOT/testbench/mmio_tb;   RTL=("${FPRO_SRCS[@]}"); TEST=${TEST:-mmio_reset_test}; COV=
      TESTS="mmio_smoke_test mmio_reset_test mmio_bit_bash_test mmio_isolation_test mmio_decode_test mmio_periph_test" ;;
*)    echo "unknown testbench $NAME; l3 or mmio"; exit 2 ;;
esac
OUT=$ROOT/build/$NAME/$SIM
mkdir -p "$OUT"

build() {
    # one absolute compile list, so every tool can run inside $OUT; rewritten only when it changes
    { grep '^+incdir+' "$TB/files.f"; printf '%s\n' "${RTL[@]}"; grep -v '^+incdir+' "$TB/files.f"; } |
        awk -v r="$ROOT" 'NF { if (sub(/^\+incdir\+/, "")) print "+incdir+" r "/" $0; else if (/^\//) print; else print r "/" $0 }' \
        > "$OUT/files.f.new"
    cmp -s "$OUT/files.f.new" "$OUT/files.f" && rm -f "$OUT/files.f.new" || mv "$OUT/files.f.new" "$OUT/files.f"
    cd "$OUT" || exit 2
    case $SIM in
    verilator)
        # Verilator skips its own run when no input file or option changed
        [ -f "$UVM_HOME/src/uvm_pkg.sv" ] || { echo "no UVM at $UVM_HOME; run make uvm-core"; exit 2; }
        verilator --binary --timing ${COV:+--coverage-user} -j "$JOBS" -Wno-fatal -Wno-lint -Wno-style --timescale 1ns/1ps \
            +define+UVM_NO_DPI +incdir+"$UVM_HOME/src" "$UVM_HOME/src/uvm_pkg.sv" \
            -f files.f --top-module tb_top -Mdir obj_dir ;;
    xcelium)
        xrun -elaborate ${COV:+-coverage U} -uvm -uvmhome CDNS-IEEE-31 -timescale 1ns/1ps -f files.f -top tb_top ;;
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

# run <test> [program dir]
run() {
    local test=$1 prog=${2:-} label=$1 rc
    local RUN=$OUT/$test ARGS="+UVM_TESTNAME=$1 ${PLUSARGS:-}"
    if [ -n "$prog" ]; then
        prog=$(cd "$prog" && pwd) || return 2
        RUN=$RUN/$(basename "$prog"); label="$test $(basename "$prog")"
        ARGS="$ARGS +imem=$prog/instr.mem +dmem=$prog/data.mem"
        [ -f "$prog/spike.trace" ] && ARGS="$ARGS +spike_trace=$prog/spike.trace"
    fi
    mkdir -p "$RUN" || return 2
    rm -f "$RUN/coverage.dat"
    (
        cd "$RUN" || exit 2
        case $SIM in
        verilator) "$OUT/obj_dir/Vtb_top" $ARGS +verilator+seed+$SEED ;;
        xcelium)   xrun -R -xmlibdirname "$OUT/xcelium.d" ${COV:+-covoverwrite} $ARGS -svseed $SEED ;;
        questa)    cd "$OUT" && qrun -simulate -outdir qrun.out -top tb_top $ARGS -sv_seed $SEED ;;
        vcs)       "$OUT/simv" $ARGS +ntb_random_seed=$SEED -no_save ;;
        *)         echo "unknown SIM=$SIM"; exit 2 ;;
        esac
    ) > "$RUN/sim.log" 2>&1
    rc=$?
    # a UVM_FATAL exits 0, so the log must also say TEST PASSED
    if [ $rc -eq 0 ] && grep -q 'TEST PASSED' "$RUN/sim.log"; then
        echo "PASS  $label"
    else
        echo "FAIL  $label (exit $rc); see $RUN/sim.log"
        grep -E 'UVM_(ERROR|FATAL) .*@|TEST FAILED' "$RUN/sim.log" | head -5
        return 1
    fi
}

# one "<test> [program dir]" line per run
job_list() {
    local d
    case $NAME:$MODE in
    l3:regress)   for d in "$PROGS"/*/; do [ -f "$d/instr.mem" ] && echo "$TEST ${d%/}"; done ;;
    l3:directed)  for d in "$ROOT"/build/l3/progs/*/; do [ -f "$d/instr.mem" ] && echo "$(basename "$d")_test ${d%/}"; done ;;
    mmio:regress) printf '%s\n' $TESTS ;;
    esac
}

regress() {
    local pass=0 fail=0 failed="" t p
    # the job list is on fd 3, so a simulator reading stdin cannot eat it
    while read -r -u 3 t p; do
        if run "$t" $p; then pass=$((pass+1)); else fail=$((fail+1)); failed="$failed $(basename "${p:-$t}")"; fi
    done 3< <(job_list)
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

case $NAME:$MODE in
*:build)                 build ;;
l3:run)                  run "$TEST" "$PROG" ;;
mmio:run)                run "$TEST" ;;
*:regress | l3:directed) regress ;;
l3:cov)                  cov ;;
*)                       echo "usage: $0 l3 build|run|regress|directed|cov, or $0 mmio build|run|regress"; exit 2 ;;
esac
