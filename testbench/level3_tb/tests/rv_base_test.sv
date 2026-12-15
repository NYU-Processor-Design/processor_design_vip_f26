// Shared by every test: config, env, reset, objection and timeout.
// By default a test ends at the program's verdict; subclasses can override
// run_program() to do more.
class rv_base_test extends uvm_test;
    `uvm_component_utils(rv_base_test)

    rv_cfg cfg;
    rv_env env;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cfg = rv_cfg::type_id::create("cfg");
        cfg.from_plusargs();
        if (cfg.imem == "")
            `uvm_fatal("NOPROG", "no program: pass +imem=<instr.mem> and +dmem=<data.mem>")
        if (!uvm_config_db#(virtual io_if)::get(this, "", "io_vif", cfg.io_vif))
            `uvm_fatal("NOVIF", "io_vif not set by tb_top")
        if (!uvm_config_db#(virtual retire_if)::get(this, "", "retire_vif", cfg.retire_vif))
            `uvm_fatal("NOVIF", "retire_vif not set by tb_top")
        uvm_config_db#(rv_cfg)::set(this, "env", "cfg", cfg);
        env = rv_env::type_id::create("env", this);
    endfunction

    function void start_of_simulation_phase(uvm_phase phase);
        apply_verbosity_plusarg();
    endfunction

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        repeat (cfg.reset_cycles) @(posedge cfg.io_vif.clk);
        cfg.io_vif.reset <= 1'b0;       // NBA: the DUT still sees reset at this edge
        `uvm_info("RUN", $sformatf("reset released, running %s", cfg.imem), UVM_LOW)
        fork
            run_program();
            begin
                repeat (cfg.max_cycles) @(posedge cfg.io_vif.clk);
                `uvm_error("TIMEOUT", $sformatf("program did not finish in %0d cycles", cfg.max_cycles))
            end
        join_any
        disable fork;
        phase.drop_objection(this);
    endtask

    virtual task run_program();
        env.verdict.done.wait_on();
        @(posedge cfg.io_vif.clk);      // let the verdict instruction reach every subscriber
    endtask
endclass
