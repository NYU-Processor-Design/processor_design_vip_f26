// Passive: the core fetches its own instructions, so there is nothing to drive.
class retire_agent extends uvm_agent;
    `uvm_component_utils(retire_agent)

    retire_monitor                  mon;
    uvm_analysis_port #(retire_txn) ap;
    virtual retire_if               vif;    // set by the env

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        mon = retire_monitor::type_id::create("mon", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        if (vif == null) `uvm_fatal("NOVIF", "retire_agent.vif not set")
        mon.vif = vif;
        ap      = mon.ap;
    endfunction
endclass
