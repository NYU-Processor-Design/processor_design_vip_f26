// One bus access. For a read, data holds what came back.
class mmio_txn extends uvm_sequence_item;
    `uvm_object_utils(mmio_txn)

    rand bit          write;
    rand logic [20:0] addr;     // word address
    rand logic [31:0] data;
    bit               cs = 1;   // 0: strobes without mmio_cs, which the subsystem must ignore

    function new(string name = "mmio_txn");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("%s slot %0d reg %0d (addr %06h) data %08h%s", write ? "write" : "read ",
                         addr[10:5], addr[4:0], addr, data, cs ? "" : " with cs=0");
    endfunction
endclass
