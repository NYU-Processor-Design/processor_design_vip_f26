// One access on the core's I/O port.
class io_txn extends uvm_sequence_item;
    `uvm_object_utils(io_txn)

    logic        write;                 // 1 = store, 0 = load
    logic [31:0] addr;
    logic [31:0] data;                  // store data, or the value the load returned

    function new(string name = "io_txn");
        super.new(name);
    endfunction

    function string convert2string();
        return write ? $sformatf("io st[%08h]=%08h", addr, data)
                     : $sformatf("io ld[%08h]=%08h", addr, data);
    endfunction
endclass
