// Sets the value an I/O register reads as: each item writes data into the register that addr selects.
// The register bank is in io_if, which also records the core's stores.
class io_driver extends uvm_driver #(io_txn);
    `uvm_component_utils(io_driver)

    virtual io_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            seq_item_port.get_next_item(req);
            vif.regs[req.addr[5:2]] = req.data;
            `uvm_info("IODRV", $sformatf("I/O register %08h reads %08h", req.addr, req.data), UVM_MEDIUM)
            seq_item_port.item_done();
        end
    endtask
endclass
