SRC        := $(wildcard src/*.sv)
MODULES    := $(basename $(notdir $(SRC)))
TABLE_GEN  := scripts/gen_control_table.py
RVT_REPO   := https://github.com/riscv-software-src/riscv-tests.git
RVT_REV    := 3df703cd52d5f0d8224e3c50bf03c6cb70efff98
RVT_DIR    := build/tools/riscv-tests
UVM_REPO   := https://github.com/accellera-official/uvm-core.git
UVM_REV    := 78c06547a2a0a29b3dc9dcafae62b75b2ff61544
UVM_DIR    := build/tools/uvm-core
SPIKE_REV  := ef932cb19348358eab0add5f82e71fe14e2d306a
SPIKE      := build/tools/spike/bin/spike
SIM        ?= verilator
TEST       ?= riscv_test_isa
RVT_SKIP   := fence_i ma_data

.PHONY: all lint l1 table-check ci isa uvm-core spike l3-build l3-random-progs l3 l3-cov mmio-build mmio soc check clean distclean

all: lint l1 isa

lint:
	@for m in $(MODULES); do \
		echo "lint $$m"; \
		out=$$(verilator --lint-only -Wall $(SRC) --top-module $$m 2>&1) || { echo "$$out"; exit 1; }; \
	done
	@echo "iverilog compile"
	@iverilog -g2012 -o /dev/null $(SRC)

l1:
	@scripts/run_l1.sh

table-check:
	@python3 $(TABLE_GEN) --check

ci: lint l1 table-check

# official rv32ui tests on core_tb; needs riscv64-unknown-elf-gcc
isa: $(RVT_DIR)
	@OUT=$(CURDIR)/build/isa sw/run_riscv_tests.sh $(abspath $(RVT_DIR))

$(RVT_DIR):
	git init -q $@
	git -C $@ fetch -q --depth 1 $(RVT_REPO) $(RVT_REV)
	git -C $@ checkout -q FETCH_HEAD

# level 3 UVM testbench; Verilator needs uvm-core (tag 2020.3.1), commercial simulators ship it
uvm-core: $(UVM_DIR)

$(UVM_DIR):
	git init -q $@
	git -C $@ fetch -q --depth 1 $(UVM_REPO) $(UVM_REV)
	git -C $@ checkout -q FETCH_HEAD

# reference model for the level 3 scoreboard
spike: $(SPIKE)

$(SPIKE):
	scripts/build_spike.sh $(SPIKE_REV) build/tools/spike-src $(abspath build/tools/spike)

# level 3 programs, rebuilt when their sources or tools change; needs riscv64-unknown-elf-gcc and dtc
# riscv-tests images in build/l3/isa, each with the Spike trace the scoreboard checks against
L3_ISA      := build/l3/isa/.stamp
# directed programs (testbench/level3_tb/programs/*.S) in build/l3/progs
L3_DIRECTED := build/l3/progs/.stamp

$(L3_ISA): $(SPIKE) scripts/build_progs.sh scripts/run_spike.sh scripts/spike_trace.py testbench/level3_tb/spike/core.dts | $(RVT_DIR)
	@SRC=$(RVT_DIR)/isa/rv32ui OUT=$(CURDIR)/build/l3/isa SKIP="$(RVT_SKIP)" scripts/build_progs.sh $(abspath $(RVT_DIR))
	@scripts/run_spike.sh build/l3/isa/*/
	@touch $@

$(L3_DIRECTED): scripts/build_progs.sh $(wildcard testbench/level3_tb/programs/*) | $(RVT_DIR)
	@scripts/build_progs.sh $(abspath $(RVT_DIR))
	@touch $@

l3-build: $(if $(filter verilator,$(SIM)),$(UVM_DIR))
	@SIM=$(SIM) UVM_HOME=$(abspath $(UVM_DIR)) scripts/run_uvm.sh l3 build

# random programs: SEEDS of them from seed FIRST, each with its Spike trace, in build/l3/random
l3-random-progs: $(SPIKE) | $(RVT_DIR)
	@rm -rf build/l3/random_src build/l3/random
	@python3 scripts/gen_random.py --seeds $(SEEDS) --first $(FIRST) --out build/l3/random_src
	@SRC=build/l3/random_src OUT=$(CURDIR)/build/l3/random scripts/build_progs.sh $(abspath $(RVT_DIR))
	@scripts/run_spike.sh build/l3/random/*/

# level 3 UVM testbench: every suite in SUITE, or one run with PROG=<program dir> (and TEST=)
SUITE ?= isa directed random
SEEDS ?= 20
FIRST ?= 1
want = $(if $(filter $(1),$(SUITE)),$(2))

ifdef PROG
l3: l3-build $(L3_ISA) $(L3_DIRECTED)
	@SIM=$(SIM) TEST=$(TEST) PROG=$(PROG) scripts/run_uvm.sh l3 run
else
l3: l3-build $(call want,isa,$(L3_ISA)) $(call want,directed,$(L3_DIRECTED)) $(call want,random,l3-random-progs)
	@rc=0; \
	$(call want,isa,SIM=$(SIM) TEST=$(TEST) scripts/run_uvm.sh l3 regress || rc=1;) \
	$(call want,directed,SIM=$(SIM) scripts/run_uvm.sh l3 directed || rc=1;) \
	$(call want,random,SIM=$(SIM) TEST=random_test PROGS=build/l3/random scripts/run_uvm.sh l3 regress || rc=1;) \
	exit $$rc
endif

# make l3, then the merged functional coverage and its holes (Verilator)
l3-cov: l3
	@SIM=$(SIM) TEST=$(TEST) scripts/run_uvm.sh l3 cov

# MMIO subsystem UVM testbench: every test, or one with TEST=<name>
mmio-build: $(if $(filter verilator,$(SIM)),$(UVM_DIR))
	@SIM=$(SIM) UVM_HOME=$(abspath $(UVM_DIR)) scripts/run_uvm.sh mmio build

mmio: mmio-build
	@SIM=$(SIM) TEST=$(TEST) scripts/run_uvm.sh mmio $(if $(filter file,$(origin TEST)),regress,run)

# peripheral unit and SoC tests (sw/check_all.sh); the timer joins when it is finished
PERIPHERALS ?= gpio pwm i2c uart spi timer
soc:
	@sw/check_all.sh $(PERIPHERALS)

# everything above; make -k check runs the rest after a failure
check: ci isa l3 mmio soc

# build outputs; the fetched and built tools in build/tools stay
clean:
	rm -rf $(filter-out build/tools,$(wildcard build/*))

distclean:
	rm -rf build
