// The registers with side effects do their job, checked at the register level
// from each core's header requirements (not the exact timing of its engine).
class mmio_periph_test extends mmio_base_test;
    `uvm_component_utils(mmio_periph_test)

    localparam int BOUND = 10_000;      // reads to wait for a core to finish something

    uvm_status_e st;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uart();
        spi();
        i2c();
        gpio();
    endtask

    function uvm_reg_data_t field(uvm_reg_data_t v, int msb, int lsb);
        return (v >> lsb) & ((1 << (msb - lsb + 1)) - 1);
    endfunction

    // read rg until bits [msb:lsb] equal want, at most `reads` times
    task wait_for(uvm_reg rg, int msb, int lsb, uvm_reg_data_t want, int reads, string what);
        uvm_reg_data_t v;
        repeat (reads) begin
            rg.read(st, v);
            if (field(v, msb, lsb) == want) return;
        end
        `uvm_error("PERIPH", $sformatf("%s: %s[%0d:%0d] never read %0h in %0d reads (last %08h)",
                                       what, rg.get_full_name(), msb, lsb, want, reads, v))
    endtask

    task expect_reg(uvm_reg rg, int msb, int lsb, uvm_reg_data_t want, string what);
        uvm_reg_data_t v;
        rg.read(st, v);
        if (field(v, msb, lsb) != want)
            `uvm_error("PERIPH", $sformatf("%s: %s[%0d:%0d] reads %0h, expected %0h (register %08h)",
                                           what, rg.get_full_name(), msb, lsb, field(v, msb, lsb), want, v))
    endtask

    // status = {tx_full, rx_empty, rx_head}; rx is idle, so nothing arrives
    task uart();
        uart_block u = env.regmodel.uart;
        uvm_reg_data_t v;
        int n;
        expect_reg(u.status, 9, 8, 2'b01, "UART after reset: TX not full, RX empty");
        u.pop.write(st, 0);
        expect_reg(u.status, 8, 8, 1, "UART: popping an empty RX queue leaves it empty");
        u.dvsr.write(st, 0);
        for (n = 0; n < 64; n++) begin
            u.tx.write(st, 8'h41 + n);
            u.status.read(st, v);
            if (field(v, 9, 9)) break;
        end
        if (n == 64) `uvm_error("PERIPH", "UART: 64 bytes queued and tx_full never set")
        wait_for(u.status, 9, 9, 0, BOUND, "UART: the TX queue drains");
    endtask

    // status = {READY, rx byte}
    task spi();
        spi_block s = env.regmodel.spi;
        expect_reg(s.status, 8, 8, 1, "SPI after reset: READY");
        s.tx.write(st, 8'hA5);
        expect_reg(s.status, 8, 8, 0, "SPI: READY drops once a transfer starts");
        wait_for(s.status, 8, 8, 1, BOUND, "SPI: the transfer finishes");
        s.ss_n.mirror(st, UVM_CHECK);
    endtask

    // status = {READY, ACK, rx byte}; cmd = {command[10:8], data}
    task i2c();
        i2c_block c = env.regmodel.i2c;
        expect_reg(c.status, 9, 9, 1, "I2C after reset: READY");
        c.cmd.write(st, 'h100);                         // WR without a START
        repeat (50) expect_reg(c.status, 9, 9, 1, "I2C: a WR before START is ignored");
        c.cmd.write(st, 'h000);                         // START
        wait_for(c.status, 9, 9, 0, 3, "I2C: READY drops once START runs");
        wait_for(c.status, 9, 9, 1, BOUND, "I2C: START finishes");
        c.cmd.write(st, 'h300);                         // STOP
        wait_for(c.status, 9, 9, 0, 3, "I2C: READY drops once STOP runs");
        wait_for(c.status, 9, 9, 1, BOUND, "I2C: STOP finishes");
    endtask

    task gpio();
        gpio_block g = env.regmodel.gpio;
        uvm_reg_data_t v;
        @(negedge vif.clk) vif.gpio_in = 8'h05;
        wait_for(g.data_in, 7, 0, 'h05, 3, "GPIO: DATA_IN follows the pins");
        expect_reg(g.edge_flags, 7, 0, 'h05, "GPIO: rising inputs set EDGE");
        g.edge_flags.write(st, 'h01);
        expect_reg(g.edge_flags, 7, 0, 'h04, "GPIO: writing 1 clears only that EDGE bit");
        @(negedge vif.clk) vif.gpio_in = 8'h00;
        repeat (4) @(negedge vif.clk);
        expect_reg(g.edge_flags, 7, 0, 'h04, "GPIO: falling inputs set nothing");
        // not in the spec: inputs already high when reset ends
        vif.gpio_in = 8'hFF;
        reset_dut();
        repeat (4) @(negedge vif.clk);
        g.edge_flags.read(st, v);
        `uvm_info("PERIPH", $sformatf("GPIO: inputs high through reset; EDGE reads %02h after reset", v), UVM_NONE)
        vif.gpio_in = 8'h00;
    endtask
endclass
