// Sends one io_txn per I/O store or load, sampled on the falling edge.
class io_monitor extends uvm_monitor;
    `uvm_component_utils(io_monitor)

    uvm_analysis_port #(io_txn) ap;
    virtual io_if vif;                  // set by the agent

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(negedge vif.clk);
            if (vif.we || vif.re) begin
                io_txn t = io_txn::type_id::create("t");
                t.write = vif.we;
                t.addr  = vif.addr;
                t.data  = vif.we ? vif.wdata : vif.rdata;
                `uvm_info("IO", t.convert2string(), UVM_HIGH)
                ap.write(t);
            end
        end
    endtask
endclass
