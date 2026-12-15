// Drives one access per clock, back to back like the CPU: inputs change on the
// falling edge and read data is taken just before the rising edge that ends the access.
class mmio_driver extends uvm_driver #(mmio_txn);
    `uvm_component_utils(mmio_driver)

    virtual mmio_if vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(negedge vif.clk);
            seq_item_port.try_next_item(req);
            if (req == null) begin
                {vif.cs, vif.wr, vif.rd} = '0;
                vif.wr_data = '0;
                continue;
            end
            vif.cs      = req.cs;
            vif.wr      = req.write;
            vif.rd      = !req.write;
            vif.addr    = req.addr;
            vif.wr_data = req.write ? req.data : '0;
            #(SAMPLE_NS);
            if (!req.write) req.data = vif.rd_data;
            seq_item_port.item_done();
        end
    endtask
endclass
