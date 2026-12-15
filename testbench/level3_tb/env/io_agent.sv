// Monitor, plus (when active) a driver and sequencer that set the values I/O registers read as.
class io_agent extends uvm_agent;
    `uvm_component_utils(io_agent)

    io_monitor                  mon;
    io_driver                   drv;
    uvm_sequencer #(io_txn)     sqr;
    uvm_analysis_port #(io_txn) ap;
    virtual io_if               vif;    // set by the env

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = io_monitor::type_id::create("mon", this);
        if (get_is_active() == UVM_ACTIVE) begin
            drv = io_driver::type_id::create("drv", this);
            sqr = uvm_sequencer #(io_txn)::type_id::create("sqr", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        if (vif == null) `uvm_fatal("NOVIF", "io_agent.vif not set")
        mon.vif = vif;
        ap      = mon.ap;
        if (get_is_active() == UVM_ACTIVE) begin
            drv.vif = vif;
            drv.seq_item_port.connect(sqr.seq_item_export);
        end
    endfunction
endclass
