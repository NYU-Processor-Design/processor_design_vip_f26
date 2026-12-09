// Shared by every test: env, reset, timeout. Subclasses put their checks in body().
class mmio_base_test extends uvm_test;
    `uvm_component_utils(mmio_base_test)

    mmio_env        env;
    virtual mmio_if vif;
    int             max_cycles = 2_000_000;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual mmio_if)::get(this, "", "vif", vif))
            `uvm_fatal("NOVIF", "vif not set by tb_top")
        uvm_config_db#(virtual mmio_if)::set(this, "env.agt", "vif", vif);
        env = mmio_env::type_id::create("env", this);
    endfunction

    // +verbosity=LOW|MEDIUM|HIGH|FULL|DEBUG; +UVM_VERBOSITY needs UVM's C library
    function void start_of_simulation_phase(uvm_phase phase);
        string v;
        if (!$value$plusargs("verbosity=%s", v)) return;
        case (v)
            "NONE":   uvm_root::get().set_report_verbosity_level_hier(UVM_NONE);
            "LOW":    uvm_root::get().set_report_verbosity_level_hier(UVM_LOW);
            "MEDIUM": uvm_root::get().set_report_verbosity_level_hier(UVM_MEDIUM);
            "HIGH":   uvm_root::get().set_report_verbosity_level_hier(UVM_HIGH);
            "FULL":   uvm_root::get().set_report_verbosity_level_hier(UVM_FULL);
            "DEBUG":  uvm_root::get().set_report_verbosity_level_hier(UVM_DEBUG);
            default:  `uvm_warning("VERBOSITY", {"unknown +verbosity=", v})
        endcase
    endfunction

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        reset_dut();
        fork
            body();
            begin
                repeat (max_cycles) @(posedge vif.clk);
                `uvm_error("TIMEOUT", $sformatf("test did not finish in %0d cycles", max_cycles))
            end
        join_any
        disable fork;
        phase.drop_objection(this);
    endtask

    virtual task body();
    endtask

    // reset for 3 clocks; the model's mirror goes back to the reset values too
    task reset_dut();
        vif.reset = 1'b1;
        repeat (3) @(posedge vif.clk);
        @(negedge vif.clk) vif.reset = 1'b0;
        env.regmodel.reset();
    endtask

    // the word address of register r in slot n, from the bus spec rather than the model
    function logic [20:0] word(int n, int r);
        return 21'(n * 32 + r);
    endfunction

    task access(input bit write, input logic [20:0] addr, inout logic [31:0] data, input bit cs = 1);
        mmio_raw_seq s = mmio_raw_seq::type_id::create("raw");
        s.write = write;
        s.addr  = addr;
        s.data  = data;
        s.cs    = cs;
        s.start(env.agt.sqr);
        data = s.data;
    endtask
endclass
