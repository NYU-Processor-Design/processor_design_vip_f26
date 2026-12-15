`timescale 1ns/1ps
`include "uvm_macros.svh"
module tb_top;
    import uvm_pkg::*;
    import rv_l3_pkg::*;    // registers the tests with the factory; Xcelium/Questa skip unimported packages

    logic clk = 1'b0;
    always #5 clk = ~clk;

    io_if     io_vif (clk);
    retire_if rif    (clk);

    // empty INIT files: the program is loaded below instead
    top #(.IMEM_INIT(""), .DMEM_INIT("")) dut (
        .clk(clk), .reset(io_vif.reset),
        .io_addr(io_vif.addr), .io_wdata(io_vif.wdata),
        .io_we(io_vif.we), .io_re(io_vif.re), .io_rdata(io_vif.rdata));

    // the only place that names DUT internals
    assign rif.valid     = ~io_vif.reset;
    assign rif.pc        = dut.pc32;
    assign rif.instr     = dut.instr;
    assign rif.next_pc   = 32'(dut.pc_next);
    assign rif.rs1_val   = dut.rs1_data;
    assign rif.rs2_val   = dut.rs2_data;
    assign rif.rd_we     = dut.RegWrite & ~io_vif.reset;
    assign rif.rd        = dut.instr[11:7];
    assign rif.rd_val    = dut.writeback_data;
    assign rif.mem_we    = dut.MemWrite & ~io_vif.reset;
    assign rif.mem_re    = dut.MemRead & ~io_vif.reset;
    assign rif.mem_addr  = dut.alu_out;
    assign rif.mem_wdata = dut.rs2_data;
    assign rif.mem_size  = dut.mem_size;

    // Backdoor program load. Packages can't reference module hierarchy, so it
    // happens here. #1 lets the memories' own fill run first; the test is
    // still holding reset.
    initial begin
        string f;
        #1;
        if ($value$plusargs("imem=%s", f)) $readmemh(f, dut.u_instr_mem.mem);
        if ($value$plusargs("dmem=%s", f)) $readmemh(f, dut.u_data_mem.mem);
    end

    // UVM never sets the exit code, so do it here once the run is over.
    // A UVM_FATAL still ends in a plain $finish (exit 0); run_uvm.sh catches
    // that by requiring "TEST PASSED" in the log.
    initial begin
        uvm_report_server rs;
        uvm_config_db#(virtual io_if)::set(null, "uvm_test_top", "io_vif", io_vif);
        uvm_config_db#(virtual retire_if)::set(null, "uvm_test_top", "retire_vif", rif);
        uvm_root::get().set_finish_on_completion(0);
        run_test();
        rs = uvm_report_server::get_server();
        if (rs.get_severity_count(UVM_ERROR) + rs.get_severity_count(UVM_FATAL) == 0) begin
            $display("TEST PASSED");
            $finish;
        end else
            $fatal(1, "TEST FAILED");
    end
endmodule
