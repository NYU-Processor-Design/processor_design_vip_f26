# Level 3 UVM Testbench

System-level testbench around `top`, written in UVM (IEEE 1800.2-2020, release 3.1).

## Simulators

| Simulator | Status | UVM |
| --- | --- | --- |
| Verilator 5.051+ | Supported and tested; the default | Accellera `uvm-core`, fetched by `make uvm-core`, compiled with `+define+UVM_NO_DPI` |
| Xcelium, Questa, VCS | Optional, for anyone with a license; `SIM=xcelium\|questa\|vcs` | The copy of UVM 2020-3.1 that ships with the simulator |

Everything needed for the Verilator flow is open source. The testbench avoids the parts of UVM that need its C library (`uvm_hdl` backdoor, regex paths, most `+UVM_*` options), so the same code runs on all four.

## Running

Programs come from `make l3-progs`, each directory holding an `instr.mem` and a `data.mem`: the riscv-tests images in `build/l3/isa/` and the directed programs in `build/l3/progs/`.

```sh
make l3-progs                             # once; builds the riscv-tests images and the directed programs
make spike l3-spike                       # once; builds Spike, writes build/l3/isa/*/spike.trace
make l3                                   # riscv_test_isa on build/l3/isa/add, Verilator
make l3 PROG=build/l3/isa/lw
make l3-isa                               # every image in build/l3/isa, then passed/failed counts
make l3-directed                          # each directed program with its own test
make l3-random SEEDS=100                  # random programs, each checked against Spike
make l3-cov                               # l3-isa and l3-directed (plus any random runs), then the merged coverage and its holes
make l3 SIM=xcelium                       # or questa, vcs
```

`make l3` builds first. A Verilator build takes about a minute and is skipped when nothing has changed.

Each run writes `build/l3/<sim>/<test>/<program>/sim.log` and prints `PASS` or `FAIL`. A run passes only if the simulator exits 0 **and** the log contains `TEST PASSED`. The log check is needed because a `UVM_FATAL` ends the run with a plain `$finish`, which exits 0.

To run on a machine without a RISC-V compiler or Spike, copy `build/l3/isa/` (with the traces), `build/l3/progs/` and `build/l3/random/` over from one that has them, and use `scripts/run_uvm.sh l3` directly (e.g. `TEST=random_test PROGS=build/l3/random scripts/run_uvm.sh l3 regress`).

## Checking against Spike

[Spike](https://github.com/riscv-software-src/riscv-isa-sim), the reference RISC-V simulator, runs each program before the simulation (`scripts/run_spike.sh`, with our memory map and `spike/core.dts`). `scripts/spike_trace.py` turns its commit log into `spike.trace`, one line per retired instruction. During the run, `rv_scoreboard` compares every instruction the core retires with the next line: PC, instruction word, register write, and store or load. The first mismatch is reported with the DUT and Spike versions and the instruction before it, and checking stops there.

`run_uvm.sh` passes `+spike_trace=` when a program has a `spike.trace`. Without one the run checks only the verdict, and the log says `Spike check off`.

`make spike` builds Spike at a pinned commit with one change: its boot ROM moves from `0x1000` to `0x2000_0000`, out of our instruction memory.

## Checkers

Besides the program's own verdict and the Spike scoreboard, two checkers run in every test:

* `nop_checker`: an undefined encoding, ECALL, EBREAK or FENCE asserts no register write and no memory access.
* `io_checker`: the I/O bus carries exactly what the instructions ask for. SW to I/O is one write of `rs2` to `rs1 + imm`, LW from I/O is one read, and nothing else reaches the bus: no other instruction, no RAM or unmapped access, nothing while reset is held. LB/LH/LBU/LHU from I/O aren't checked, because the spec doesn't say what they do.

## Directed tests

Program `programs/<name>.S` runs with test `<name>_test`. The programs use the riscv-tests macros (`TEST_CASE`, `TEST_PASSFAIL`) with `sw/riscv_test.h`, and are built like the riscv-tests. They have no Spike trace: they test where this core differs from Spike (NOPs where Spike traps, unmapped addresses where Spike faults, I/O values Spike doesn't know).

| Test | What it checks |
| --- | --- |
| `undef_test` | Undefined encodings (unknown opcodes, undefined `funct3` on loads, stores, branches and `jalr`, all zeros, all ones), ECALL, EBREAK, FENCE, FENCE.I and a CSR instruction write no register, touch no memory or I/O and don't jump |
| `mem_map_test` | First and last RAM word and byte; one word past each end of RAM and further-out addresses read 0 and don't alias into RAM; unmapped loads of every size read 0 |
| `io_bus_test` | LW returns values the test sets through the I/O agent; SW writes the register it addresses, also with a negative offset; SB and SH to I/O change nothing; RAM accesses stay off the bus |
| `reset_test` | Reset while the program loops on I/O stores, with a store in flight: nothing reaches the bus during reset, the first instruction afterwards is at 0, and RAM keeps its contents |

Encodings that differ from a defined instruction only in `funct7` bits other than bit 30 (for example `mul`) are left out of `undef_test`: `docs/control_table.csv` decodes them as that instruction.

## Random programs

`scripts/gen_random.py` writes one program per seed (`build/l3/random_src/rand_<seed>.S`); `make l3-random` compiles them, runs Spike on each for its trace, and runs each with `random_test`. The programs check nothing themselves: the Spike scoreboard checks every instruction.

A program first gives every register a value, then runs about 1,500 instructions: all 37 instructions on all 31 registers, source operands often set to a corner value just before use, aligned loads and stores at random offsets in a block of random data, forward branches (often with equal operands), loops ending in each of the six branches, and forward and backward `jal`/`jalr` (sometimes with bit 0 of the target set). Every program ends: branches go forward, loops count down a register their body doesn't write, and a backward jump is only reached through a block that leaves forward. They leave out what this core does differently from Spike (undefined encodings, ECALL/EBREAK, I/O loads, unmapped addresses), which the directed tests cover.

The same seed always gives the same program, so a failing seed can be rerun with `make l3 TEST=random_test PROG=build/l3/random/rand_<seed>`.

## Functional coverage

`rv_coverage` samples every retired instruction. Each covergroup is sampled only for the instructions it applies to, so every bin can be reached:

| Covergroup | What it covers |
| --- | --- |
| `cg_op` | Each of the 37 instructions |
| `cg_nop` | Each kind of NOP: undefined encoding, ECALL, EBREAK, FENCE, FENCE.I, other SYSTEM (CSR) |
| `cg_reg` | Every register as `rd`, `rs1` and `rs2`; `rd = rs1` and `rs1 = rs2` |
| `cg_alu` | Arithmetic, logic and compare instructions × corner values of each operand (zero, one, -1, most positive, most negative, other positive, other negative; immediates use their 12-bit corners) |
| `cg_shift` | Shifts × the shifted value's corner, and × shift amount 0, 1, 2–30, 31 |
| `cg_upper` | `lui` and `auipc` with the immediate's top bit clear and set |
| `cg_cmp` | `slt*` and branches × how the operands compare: equal, less, greater, and the two cases where signed and unsigned comparison disagree |
| `cg_branch`, `cg_jump` | Forward and backward branches and jumps, `jal`/`jalr` with and without a link, `jalr` targets with bit 0 set |
| `cg_mem`, `cg_mem_byte`, `cg_mem_half`, `cg_load_ext` | Offset sign; loads and stores to RAM, I/O and unmapped addresses; LW, SW and the ignored SB and SH to I/O; every aligned byte and halfword offset; sign/zero extension of loaded bytes and halfwords |

`make l3-cov` merges the runs from `make l3-isa`, `make l3-directed` and the last `make l3-random` with `verilator_coverage`, prints each covergroup and coverpoint, then lists the empty bins. The merged database and the full per-bin report go to `build/l3/verilator/`. `verilator_coverage --rank build/l3/verilator/riscv_test_isa/*/coverage.dat` shows which programs add coverage that no other program does.

Verilator limits how covergroups can be written: a crossed coverpoint must name each bin (a `bins b[]` array that is crossed collapses into one bin), `binsof`/`intersect` in crosses are ignored, an enum coverpoint needs explicit bins (automatic bins cover every value of its width), and `get_coverage()` returns 0. On the other simulators each `sim.log` reports the covergroup percentages (`[COV]`); merge them with the simulator's own coverage tool.

## Tests

| Test | What it does |
| --- | --- |
| `riscv_test_isa` | Runs one riscv-tests image until it stores its verdict to I/O register 0 (`1` = pass, `(n<<1)\|1` = failed in test n), checking every instruction against Spike when a trace is given |
| `random_test` | Runs one random program; only the Spike scoreboard and the checkers decide |
| `error_test` | Same, then reports a deliberate `uvm_error`. Must end in `TEST FAILED` and a nonzero exit |

Plusargs: `+UVM_TESTNAME=`, `+imem=`, `+dmem=`, `+spike_trace=`, `+max_cycles=` (default 200000), `+verbosity=LOW|MEDIUM|HIGH|FULL|DEBUG` (`HIGH` prints every retired instruction and I/O access). Pass extra plusargs with `PLUSARGS=`, e.g. `make l3 PLUSARGS=+verbosity=HIGH`.

## Layout

| Path | Purpose |
| --- | --- |
| `files.f` | Testbench compile list, relative to the repo root. `scripts/run_uvm.sh` puts the RTL from `sw/hdl_files.sh` in front of it and makes every path absolute, so each tool can run in `build/l3/<sim>/` |
| `tb_top.sv` | Clock, DUT, interfaces, backdoor program load, `run_test()`, exit code. The only file that names DUT internals |
| `if/io_if.sv` | The core's ports (including `reset`, driven by the test) and the I/O register bank that answers reads |
| `if/retire_if.sv` | One retired instruction per cycle, from DUT internals; read by the monitors |
| `rv_l3_pkg.sv` | The package that `include`s every class |
| `env/` | `rv_isa` (RV32I decoder and disassembler), `rv_cfg` (interfaces and settings), `rv_env`, the retire agent (monitor) and the I/O agent (monitor, driver, sequencer), `verdict_checker`, `spike_trace_reader`, `rv_scoreboard`, `rv_coverage`, `nop_checker`, `io_checker`, and the I/O driver with `io_set_seq` |
| `spike/core.dts` | Device tree for Spike: its defaults minus the UART that would overlap our RAM |
| `programs/` | Directed test programs |
| `tests/` | `rv_base_test` (config, env, reset, objection, timeout; ends at the verdict), `riscv_test_isa`, `error_test`, and the directed tests in `directed_tests.sv` |
