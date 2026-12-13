`include "uvm_macros.svh"
package rv_l3_pkg;
    import uvm_pkg::*;
    `include "uvm_verbosity.svh"

    `include "env/rv_isa.sv"
    `include "env/rv_cfg.sv"
    `include "env/retire_txn.sv"
    `include "env/io_txn.sv"
    `include "env/retire_monitor.sv"
    `include "env/retire_agent.sv"
    `include "env/io_monitor.sv"
    `include "env/io_driver.sv"
    `include "env/io_seqs.sv"
    `include "env/io_agent.sv"
    `include "env/verdict_checker.sv"
    `include "env/spike_trace_reader.sv"
    `include "env/rv_scoreboard.sv"
    `include "env/rv_coverage.sv"
    `include "env/nop_checker.sv"
    `include "env/io_checker.sv"
    `include "env/rv_env.sv"

    `include "tests/rv_base_test.sv"
    `include "tests/riscv_test_isa.sv"
    `include "tests/directed_tests.sv"
endpackage
