`include "uvm_macros.svh"
`include "fpro_map.svh"
package mmio_pkg;
    import uvm_pkg::*;
    `include "uvm_verbosity.svh"

    localparam int CLK_NS    = 40;              // 25 MHz, the SoC clock
    localparam int SAMPLE_NS = CLK_NS/2 - 2;    // read data is taken 2 ns before the rising edge

    `include "env/mmio_txn.sv"
    `include "env/mmio_driver.sv"
    `include "env/mmio_monitor.sv"
    `include "env/mmio_agent.sv"
    `include "env/mmio_adapter.sv"
    `include "env/mmio_regs.sv"
    `include "env/mmio_env.sv"

    `include "tests/mmio_bus_seqs.sv"
    `include "tests/mmio_base_test.sv"
    `include "tests/mmio_reg_tests.sv"
    `include "tests/mmio_bus_tests.sv"
    `include "tests/mmio_periph_tests.sv"
endpackage
