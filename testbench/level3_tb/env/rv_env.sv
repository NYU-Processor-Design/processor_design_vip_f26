class rv_env extends uvm_env;
    `uvm_component_utils(rv_env)

    rv_cfg          cfg;
    retire_agent    retire_agt;
    io_agent        io_agt;
    verdict_checker verdict;
    rv_scoreboard   sb;
    rv_coverage     cov;
    nop_checker     nop;
    io_checker      bus;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(rv_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "rv_env needs a cfg from the test")
        retire_agt = retire_agent::type_id::create("retire_agt", this);
        io_agt     = io_agent::type_id::create("io_agt", this);
        verdict    = verdict_checker::type_id::create("verdict", this);
        sb         = rv_scoreboard::type_id::create("sb", this);
        cov        = rv_coverage::type_id::create("cov", this);
        nop        = nop_checker::type_id::create("nop", this);
        bus        = io_checker::type_id::create("bus", this);
        retire_agt.vif       = cfg.retire_vif;
        io_agt.vif           = cfg.io_vif;
        bus.vif              = cfg.io_vif;
        verdict.verdict_addr = cfg.verdict_addr;
        if (cfg.spike_trace != "") begin
            sb.spike = spike_trace_reader::type_id::create("spike");
            if (!sb.spike.open(cfg.spike_trace))
                `uvm_fatal("NOTRACE", {"cannot open ", cfg.spike_trace})
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        io_agt.ap.connect(verdict.analysis_export);
        retire_agt.ap.connect(sb.analysis_export);
        retire_agt.ap.connect(cov.analysis_export);
        retire_agt.ap.connect(nop.analysis_export);
        retire_agt.ap.connect(bus.retire_export);
        io_agt.ap.connect(bus.io_export);
    endfunction
endclass
