// A write through the register model lands where the bus spec says it should.
class mmio_smoke_test extends mmio_base_test;
    `uvm_component_utils(mmio_smoke_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uvm_status_e st;
        logic [31:0] d;
        env.regmodel.scratch.r[2].write(st, 32'hA5A5_0001);
        access(0, word(`S6_SCRATCH, 2), d);
        if (d !== 32'hA5A5_0001)
            `uvm_error("ADDR", $sformatf("scratch r2 written through the model, but slot %0d reg 2 reads %08h", `S6_SCRATCH, d))
        env.regmodel.scratch.r[2].mirror(st, UVM_CHECK);
    endtask
endclass

// Every register reads its reset value.
class mmio_reset_test extends mmio_base_test;
    `uvm_component_utils(mmio_reset_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uvm_reg_hw_reset_seq seq = uvm_reg_hw_reset_seq::type_id::create("seq");
        seq.model = env.regmodel;
        seq.start(null);
    endtask
endclass

// Every bit of every plain register writes and reads back; unused bits read 0.
class mmio_bit_bash_test extends mmio_base_test;
    `uvm_component_utils(mmio_bit_bash_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uvm_reg_bit_bash_seq seq = uvm_reg_bit_bash_seq::type_id::create("seq");
        seq.model = env.regmodel;
        seq.start(null);
    endtask
endclass
