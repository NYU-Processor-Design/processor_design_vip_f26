// Publishes every access the subsystem sees (mmio_cs high), sampled just
// before the rising edge that ends it.
class mmio_monitor extends uvm_monitor;
    `uvm_component_utils(mmio_monitor)

    virtual mmio_if vif;
    uvm_analysis_port #(mmio_txn) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    task run_phase(uvm_phase phase);
        mmio_txn t;
        forever begin
            @(negedge vif.clk);
            #(SAMPLE_NS);
            if (vif.cs !== 1'b1 || !(vif.wr || vif.rd)) continue;
            t = mmio_txn::type_id::create("t");
            t.write = vif.wr;
            t.addr  = vif.addr;
            t.data  = vif.wr ? vif.wr_data : vif.rd_data;
            `uvm_info("MON", t.convert2string(), UVM_HIGH)
            ap.write(t);
        end
    endtask
endclass
