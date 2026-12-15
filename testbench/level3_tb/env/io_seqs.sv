// Sets I/O registers to the values in `values`, keyed by address.
class io_set_seq extends uvm_sequence #(io_txn);
    `uvm_object_utils(io_set_seq)

    logic [31:0] values[logic [31:0]];

    function new(string name = "io_set_seq");
        super.new(name);
    endfunction

    task body();
        foreach (values[a]) begin
            req = io_txn::type_id::create("req");
            start_item(req);
            req.write = 1'b1;
            req.addr  = a;
            req.data  = values[a];
            finish_item(req);
        end
    endtask
endclass
