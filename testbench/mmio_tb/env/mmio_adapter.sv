// Register model (byte addresses, as software sees them) <-> bus (word addresses).
class mmio_adapter extends uvm_reg_adapter;
    `uvm_object_utils(mmio_adapter)

    function new(string name = "mmio_adapter");
        super.new(name);
    endfunction

    virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
        mmio_txn t = mmio_txn::type_id::create("t");
        t.write = (rw.kind == UVM_WRITE);
        t.addr  = rw.addr[22:2];
        t.data  = rw.data[31:0];
        return t;
    endfunction

    virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
        mmio_txn t;
        if (!$cast(t, bus_item)) `uvm_fatal("ADAPTER", "not an mmio_txn")
        rw.kind    = t.write ? UVM_WRITE : UVM_READ;
        rw.addr    = {t.addr, 2'b00};
        rw.data    = t.data;
        rw.n_bits  = 32;
        rw.byte_en = '1;
        rw.status  = UVM_IS_OK;
    endfunction
endclass
