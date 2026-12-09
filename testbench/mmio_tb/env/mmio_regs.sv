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

    scratch_block scratch;

    function new(string name = "mmio");
        super.new(name, UVM_NO_COVERAGE);
    endfunction

    virtual function void build();
        default_map = create_map("map", 0, 4, UVM_LITTLE_ENDIAN, 1);
        scratch = scratch_block::type_id::create("scratch");
        add_slot(scratch, `S6_SCRATCH);
        lock_model();
    endfunction

    protected function void add_slot(mmio_slot_block b, int slot);
        b.configure(this);
        b.build();
        default_map.add_submap(b.default_map, slot * 128);
    endfunction
endclass
