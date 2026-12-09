SRC        := $(wildcard src/*.sv)
MODULES    := $(basename $(notdir $(SRC)))
TABLE_GEN  := scripts/gen_control_table.py
LINT_CONFIG := build/lint_stubs.vlt
RVT_REPO   := https://github.com/riscv-software-src/riscv-tests.git
RVT_REV    := 3df703cd52d5f0d8224e3c50bf03c6cb70efff98
RVT_DIR    := build/riscv-tests
UVM_REPO   := https://github.com/accellera-official/uvm-core.git
UVM_REV    := 78c06547a2a0a29b3dc9dcafae62b75b2ff61544
UVM_DIR    := build/uvm-core
SPIKE_REV  := ef932cb19348358eab0add5f82e71fe14e2d306a
SPIKE      := build/spike/bin/spike
SIM        ?= verilator
TEST       ?= riscv_test_isa
PROG       ?= build/isa/add

# Stubs whose lint warnings are not enforced yet. Remove a module from this
# list in the PR that implements it.
LINT_SKIP  :=

.PHONY: all lint l1 table-check ci isa uvm-core spike l3-spike l3-build l3 l3-isa l3-progs l3-directed l3-random l3-cov mmio-build mmio clean

all: lint l1 isa

lint:
	@mkdir -p build
	@printf '%s\n' '`verilator_config' > $(LINT_CONFIG)
	@for m in $(LINT_SKIP); do \
		printf 'lint_off -rule UNUSEDSIGNAL -file "src/%s.sv"\n' "$$m"; \
		printf 'lint_off -rule UNDRIVEN -file "src/%s.sv"\n' "$$m"; \
	done >> $(LINT_CONFIG)
	@for m in $(MODULES); do \
		if echo " $(LINT_SKIP) " | grep -q " $$m "; then \
			echo "lint $$m (stub, warnings not enforced)"; flags=-Wno-fatal; \
		else \
			echo "lint $$m"; flags=-Wall; \
		fi; \
		out=$$(verilator --lint-only $$flags $(LINT_CONFIG) $(SRC) --top-module $$m 2>&1) || { echo "$$out"; exit 1; }; \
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
	scripts/build_spike.sh $(SPIKE_REV) build/spike-src $(abspath build/spike)

# expected traces next to each riscv-tests image (build/isa/*/spike.trace)
l3-spike: $(SPIKE)
	@scripts/run_spike.sh

l3-build: $(if $(filter verilator,$(SIM)),$(UVM_DIR))
	@SIM=$(SIM) UVM_HOME=$(abspath $(UVM_DIR)) scripts/run_l3.sh build

l3: l3-build
	@SIM=$(SIM) TEST=$(TEST) PROG=$(PROG) scripts/run_l3.sh run

# every riscv-tests image from make isa
l3-isa: l3-build
	@SIM=$(SIM) TEST=$(TEST) scripts/run_l3.sh regress

# directed test programs (testbench/level3_tb/programs/*.S) into build/l3/progs; needs riscv64-unknown-elf-gcc
l3-progs: $(RVT_DIR)
	@scripts/build_progs.sh $(abspath $(RVT_DIR))

# every directed program with its own test
l3-directed: l3-build
	@SIM=$(SIM) scripts/run_l3.sh directed

# SEEDS random programs: generate, compile, Spike traces, then run each against Spike
SEEDS ?= 100
l3-random: l3-build $(SPIKE) $(RVT_DIR)
	@python3 scripts/gen_random.py --seeds $(SEEDS) --out build/l3/random_src
	@SRC=build/l3/random_src OUT=$(CURDIR)/build/l3/random scripts/build_progs.sh $(abspath $(RVT_DIR))
	@scripts/run_spike.sh build/l3/random/*/
	@SIM=$(SIM) TEST=random_test PROGS=build/l3/random scripts/run_l3.sh regress

# functional coverage over the riscv-tests, directed and random programs (Verilator)
l3-cov: l3-isa l3-directed
	@SIM=$(SIM) TEST=$(TEST) scripts/run_l3.sh cov

# MMIO subsystem UVM testbench: every test, or one with TEST=<name>
mmio-build: $(if $(filter verilator,$(SIM)),$(UVM_DIR))
	@SIM=$(SIM) UVM_HOME=$(abspath $(UVM_DIR)) scripts/run_mmio.sh build

mmio: mmio-build
	@SIM=$(SIM) TEST=$(TEST) scripts/run_mmio.sh $(if $(filter command line,$(origin TEST)),run,regress)

clean:
	rm -rf build
