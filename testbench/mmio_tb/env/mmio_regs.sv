// Register model of fpro_mmio_sys, from the register maps in each fpro/fpro_*.sv header.
// Addresses are in bytes, as software sees them: register r of slot n is at n*128 + r*4.

// A register whose fields the owning slot block adds.
class mmio_reg extends uvm_reg;
    `uvm_object_utils(mmio_reg)

    function new(string name = "mmio_reg");
        super.new(name, 32, UVM_NO_COVERAGE);
    endfunction
endclass

// Base of every slot. Each register is 32 bits wide; the bits a core doesn't
// implement are a read-only field "unused" that must read 0.
class mmio_slot_block extends uvm_reg_block;
    `uvm_object_utils(mmio_slot_block)

    function new(string name = "mmio_slot_block");
        super.new(name, UVM_NO_COVERAGE);
    endfunction

    virtual function void build();
        default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN, 1);
    endfunction

    // A register at word offset `offset` with one field of `width` bits.
    // skip names the resource that keeps UVM's built-in sequences off it:
    // NO_REG_TESTS for registers with side effects, NO_REG_BIT_BASH_TEST for ones bit-bashing would upset.
    protected function mmio_reg add_reg(string name, int offset, int width, string access,
                                        uvm_reg_data_t reset, bit vol = 0, string skip = "");
        mmio_reg      r = mmio_reg::type_id::create(name);
        uvm_reg_field f = uvm_reg_field::type_id::create("value");
        uvm_reg_field z;
        r.configure(this);
        f.configure(r, width, 0, access, vol, reset, 1, 0, 0);
        if (width < 32) begin
            z = uvm_reg_field::type_id::create("unused");
            z.configure(r, 32 - width, width, "RO", 0, 0, 1, 0, 0);
        end
        default_map.add_reg(r, offset * 4, "RW");
        if (skip != "") uvm_resource_db#(bit)::set({"REG::", r.get_full_name()}, skip, 1);
        return r;
    endfunction
endclass

// slot 0: 48-bit timer
class timer_block extends mmio_slot_block;
    `uvm_object_utils(timer_block)

    mmio_reg count_lo, count_hi, ctrl;

    function new(string name = "timer");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        count_lo = add_reg("count_lo", 0, 32, "RO", 0, 1, "NO_REG_TESTS");
        count_hi = add_reg("count_hi", 1, 16, "RO", 0, 1, "NO_REG_TESTS");
        ctrl     = add_reg("ctrl",     2,  1, "RW", 1, 0, "NO_REG_BIT_BASH_TEST");  // go; bit 1 (clear) reads 0
    endfunction
endclass

// slot 1: UART
class uart_block extends mmio_slot_block;
    `uvm_object_utils(uart_block)

    mmio_reg status, dvsr, tx, pop;

    function new(string name = "uart");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        status = add_reg("status", 0, 10, "RO", 'h100, 1, "NO_REG_TESTS");  // {tx_full, rx_empty, rx_head}
        dvsr   = add_reg("dvsr",   1, 11, "RW", 162);   // (25 MHz + 8*9600) / (16*9600) - 1
        tx     = add_reg("tx",     2,  8, "WO", 0, 0, "NO_REG_TESTS");
        pop    = add_reg("pop",    3,  1, "WO", 0, 0, "NO_REG_TESTS");
    endfunction
endclass

// slot 2: GPIO
class gpio_block extends mmio_slot_block;
    `uvm_object_utils(gpio_block)

    mmio_reg data_out, data_in, edge_flags;

    function new(string name = "gpio");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        data_out   = add_reg("data_out",   0, `N_LED,        "RW",  0);
        data_in    = add_reg("data_in",    1, `N_BTN+`N_SW,  "RO",  0, 1, "NO_REG_TESTS");
        edge_flags = add_reg("edge_flags", 2, `N_BTN+`N_SW,  "W1C", 0, 1, "NO_REG_TESTS");
    endfunction
endclass

// slot 3: SPI master
class spi_block extends mmio_slot_block;
    `uvm_object_utils(spi_block)

    mmio_reg status, ss_n, tx, ctrl;

    function new(string name = "spi");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        status = add_reg("status", 0,  9, "RO", 'h100, 1, "NO_REG_TESTS");   // {READY, rx byte}
        ss_n   = add_reg("ss_n",   1, `N_SPI_SS, "RW", (1 << `N_SPI_SS) - 1);
        tx     = add_reg("tx",     2,  8, "WO", 0, 0, "NO_REG_TESTS");      // starts a transfer
        ctrl   = add_reg("ctrl",   3, 18, "RW", 12);                         // {CPHA, CPOL, dvsr}
    endfunction
endclass

// slot 4: I2C master
class i2c_block extends mmio_slot_block;
    `uvm_object_utils(i2c_block)

    mmio_reg status, dvsr, cmd;

    function new(string name = "i2c");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        status = add_reg("status", 0, 10, "RO", 'h200, 1, "NO_REG_TESTS");  // {READY, ACK, rx byte}
        dvsr   = add_reg("dvsr",   1, 16, "RW", 62);
        cmd    = add_reg("cmd",    2, 11, "WO", 0, 0, "NO_REG_TESTS");      // {command, data}
    endfunction
endclass

// slot 5: PWM, 8 channels
class pwm_block extends mmio_slot_block;
    `uvm_object_utils(pwm_block)

    mmio_reg dvsr, duty[`N_PWM];

    function new(string name = "pwm");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        dvsr = add_reg("dvsr", 0, 32, "RW", 97);   // (25 MHz + 128000) / 256000 - 1
        foreach (duty[n]) duty[n] = add_reg($sformatf("duty%0d", n), 16 + n, 9, "RW", 0);
    endfunction
endclass

// slot 6: four plain registers
class scratch_block extends mmio_slot_block;
    `uvm_object_utils(scratch_block)

    mmio_reg r[4];

    function new(string name = "scratch");
        super.new(name);
    endfunction

    virtual function void build();
        super.build();
        foreach (r[i]) r[i] = add_reg($sformatf("r%0d", i), i, 32, "RW", 0);
    endfunction
endclass

// The whole subsystem: one block per slot that has a core.
class mmio_reg_model extends uvm_reg_block;
    `uvm_object_utils(mmio_reg_model)

    // timer_block   timer;     // enable once fpro_timer is connected in fpro_mmio_sys
    uart_block    uart;
    gpio_block    gpio;
    spi_block     spi;
    i2c_block     i2c;
    pwm_block     pwm;
    scratch_block scratch;

    function new(string name = "mmio");
        super.new(name, UVM_NO_COVERAGE);
    endfunction

    virtual function void build();
        default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN, 1);
        // timer = timer_block::type_id::create("timer");      add_slot(timer, `S0_SYS_TIMER);
        uart    = uart_block::type_id::create("uart");       add_slot(uart,    `S1_UART);
        gpio    = gpio_block::type_id::create("gpio");       add_slot(gpio,    `S2_GPIO);
        spi     = spi_block::type_id::create("spi");         add_slot(spi,     `S3_SPI);
        i2c     = i2c_block::type_id::create("i2c");         add_slot(i2c,     `S4_I2C);
        pwm     = pwm_block::type_id::create("pwm");         add_slot(pwm,     `S5_PWM);
        scratch = scratch_block::type_id::create("scratch"); add_slot(scratch, `S6_SCRATCH);
        lock_model();
    endfunction

    protected function void add_slot(mmio_slot_block b, int slot);
        b.configure(this);
        b.build();
        default_map.add_submap(b.default_map, slot * 128);
    endfunction
endclass
