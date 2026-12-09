`timescale 1ns/1ps
`include "fpro_map.svh"
// fpro_mmio_sys with its bus on mmio_if and its other pins held idle:
// UART rx high, SPI MISO low, I2C lines pulled up (only the master drives them).
module tb_top;
    import uvm_pkg::*;
    import mmio_pkg::*;

    logic clk = 1'b0;
    always #(CLK_NS/2) clk = ~clk;

    mmio_if vif (clk);

    logic [`N_LED-1:0]    gpio_out;
    logic [`N_SPI_SS-1:0] spi_ss_n;
    logic [`N_PWM-1:0]    pwm;
    logic                 uart_tx, spi_sclk, spi_mosi, i2c_scl_o, i2c_sda_o;

    fpro_mmio_sys #(.N_SLOTS(16)) dut (
        .clk(clk), .reset(vif.reset),
        .mmio_cs(vif.cs), .mmio_wr(vif.wr), .mmio_rd(vif.rd), .mmio_addr(vif.addr),
        .mmio_wr_data(vif.wr_data), .mmio_rd_data(vif.rd_data),
        .gpio_in(vif.gpio_in), .gpio_out(gpio_out),
        .uart_rx(1'b1), .uart_tx(uart_tx),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(1'b0), .spi_ss_n(spi_ss_n),
        .i2c_scl_o(i2c_scl_o), .i2c_sda_o(i2c_sda_o), .i2c_scl_i(i2c_scl_o), .i2c_sda_i(i2c_sda_o),
        .pwm(pwm));

    initial begin
        vif.reset = 1'b1;
        {vif.cs, vif.wr, vif.rd} = '0;
        vif.addr = '0;
        vif.wr_data = '0;
        vif.gpio_in = '0;
    end

    // UVM never sets the exit code, so do it here once the run is over.
    // A UVM_FATAL still ends in a plain $finish (exit 0); run_mmio.sh catches
    // that by requiring "TEST PASSED" in the log.
    initial begin
        uvm_report_server rs;
        uvm_config_db#(virtual mmio_if)::set(null, "uvm_test_top", "vif", vif);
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
