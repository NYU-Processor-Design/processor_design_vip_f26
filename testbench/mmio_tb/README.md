# MMIO subsystem UVM testbench

Checks `fpro_mmio_sys` (the slot decoder, how each core is connected, and each core's registers) from its FPro bus, against a UVM register model of every slot. Pin-level behaviour (baud rates, SPI and I2C waveforms, PWM timing) is left to the unit tests in `testbench/unit` and to `tb_soc`.

## Running

```
make mmio                          # build, then every test
make mmio TEST=mmio_decode_test    # one test
make mmio SIM=questa               # xcelium, questa or vcs instead of Verilator
```

Verilator needs UVM from `make uvm-core` (fetched on first use). Each run writes `build/mmio/<sim>/<test>/sim.log` and prints `PASS` or `FAIL`; as in level 3, a run passes only if the simulator exits 0 and the log says `TEST PASSED`. `make mmio TEST=<name> PLUSARGS=+verbosity=HIGH` logs every bus access.

## Tests

| Test | Checks |
|---|---|
| `mmio_smoke_test` | a write through the model lands at the address the bus spec gives (slot × 32 + register) |
| `mmio_reset_test` | every register reads its reset value (UVM's `uvm_reg_hw_reset_seq`) |
| `mmio_bit_bash_test` | every bit of every plain register writes and reads back, and unused bits read 0 (`uvm_reg_bit_bash_seq`) |
| `mmio_isolation_test` | random values into every plain register, junk into unused slots and undefined offsets, every register read back twice: a write to one place changes nothing elsewhere, and reads change nothing |
| `mmio_decode_test` | every slot 0-63 × offset 0-31: slots without a core read `FFFF_FFFF`, undefined offsets in a core's slot read 0, writes with `mmio_cs` low change nothing |
| `mmio_periph_test` | registers with side effects: UART TX queue fills and drains, popping an empty RX queue; SPI READY drops and returns; I2C ignores a WR before START, START and STOP run; GPIO DATA_IN follows the pins, rising inputs set EDGE, writing 1 clears only that bit |

The pins are held idle: UART rx high, SPI MISO low, I2C lines pulled up (only the master drives them). The GPIO inputs come from `mmio_if.gpio_in`, which `mmio_periph_test` drives.

## The register model

`env/mmio_regs.sv` has one block per slot, written from the register map in each `fpro/fpro_*.sv` header. Every register is 32 bits: the bits a core implements are one field, and the rest are a read-only field that must read 0. Registers with side effects (UART TX and pop, SPI TX, the I2C command, GPIO EDGE) and registers the hardware changes (status, DATA_IN) are marked `NO_REG_TESTS`, so only `mmio_periph_test` writes them.

When a test fails, the message names the register, e.g. `Register "mmio.spi.ctrl" value read from DUT (0xd) does not match mirrored value (0xc)`. Either the core or its header is wrong; the header is the spec.

**Adding a core.** Write a block class like `pwm_block` (one `add_reg` per register: name, word offset, width, access, reset value), then create it and `add_slot` it in `mmio_reg_model::build()`. Until a slot has a block, `mmio_decode_test` expects it to read `FFFF_FFFF` and fails if it doesn't.

**The timer.** `timer_block` is written but commented out in `mmio_reg_model`, because `fpro_mmio_sys` still has the placeholder in slot 0. Once `fpro_timer` is connected there, uncomment its two lines; `fpro/fpro_timer.sv` is already compiled, from `sw/hdl_files.sh`.

## Layout

```
tb_top.sv          fpro_mmio_sys, idle pins, verdict
mmio_if.sv         the FPro bus and the GPIO inputs
mmio_pkg.sv        package: includes everything below
env/               transaction, driver, monitor, agent, adapter, register model, env
tests/             base test, raw-access sequence, tests
files.f            testbench sources, relative to the repo root; the RTL comes from sw/hdl_files.sh
```
