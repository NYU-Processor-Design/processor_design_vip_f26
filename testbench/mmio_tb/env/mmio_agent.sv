class mmio_agent extends uvm_agent;
    `uvm_component_utils(mmio_agent)

    mmio_driver                drv;
    mmio_monitor               mon;
    uvm_sequencer #(mmio_txn)  sqr;
    uvm_analysis_port #(mmio_txn) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        virtual mmio_if vif;
        if (!uvm_config_db#(virtual mmio_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "vif not set")
        mon = mmio_monitor::type_id::create("mon", this);
        mon.vif = vif;
        if (get_is_active() == UVM_ACTIVE) begin
            drv = mmio_driver::type_id::create("drv", this);
            sqr = uvm_sequencer#(mmio_txn)::type_id::create("sqr", this);
            drv.vif = vif;
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        ap = mon.ap;
        if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
endclass
