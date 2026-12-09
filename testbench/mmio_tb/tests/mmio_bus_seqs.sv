// One raw bus access, for what the register model doesn't cover:
// unused slots, undefined offsets, and accesses with cs = 0.
class mmio_raw_seq extends uvm_sequence #(mmio_txn);
    `uvm_object_utils(mmio_raw_seq)

    bit          write;
    logic [20:0] addr;
    logic [31:0] data;
    bit          cs = 1;

    function new(string name = "mmio_raw_seq");
        super.new(name);
    endfunction

    task body();
        mmio_txn t = mmio_txn::type_id::create("t");
        start_item(t);
        t.write = write;
        t.addr  = addr;
        t.data  = data;
        t.cs    = cs;
        finish_item(t);
        data = t.data;
    endtask
endclass
