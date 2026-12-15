// Agent, register model and predictor: every access the monitor sees updates the model.
class mmio_env extends uvm_env;
    `uvm_component_utils(mmio_env)

    mmio_agent                   agt;
    mmio_reg_model               regmodel;
    mmio_adapter                 adapter;
    uvm_reg_predictor #(mmio_txn) predictor;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        agt       = mmio_agent::type_id::create("agt", this);
        predictor = uvm_reg_predictor#(mmio_txn)::type_id::create("predictor", this);
        adapter   = mmio_adapter::type_id::create("adapter");
        regmodel  = mmio_reg_model::type_id::create("mmio");
        regmodel.build();
    endfunction

    function void connect_phase(uvm_phase phase);
        regmodel.default_map.set_sequencer(agt.sqr, adapter);
        regmodel.default_map.set_auto_predict(0);
        predictor.map     = regmodel.default_map;
        predictor.adapter = adapter;
        agt.ap.connect(predictor.bus_in);
    endfunction
endclass
