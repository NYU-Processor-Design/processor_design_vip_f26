// Directed tests: program <name>.S in programs/ runs with test <name>_test.
// Most need nothing beyond running the program; the env's checkers do the rest.

class undef_test extends rv_base_test;
    `uvm_component_utils(undef_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

class mem_map_test extends rv_base_test;
    `uvm_component_utils(mem_map_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

// Sets I/O registers 1 and 15 for io_bus.S to read.
class io_bus_test extends rv_base_test;
    `uvm_component_utils(io_bus_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_program();
        io_set_seq seq = io_set_seq::type_id::create("seq");
        seq.values[32'hC000_0004] = 32'hDEAD_BEEF;
        seq.values[32'hC000_003C] = 32'h8000_0001;
        seq.start(env.io_agt.sqr);      // zero time: before the program's first I/O read
        super.run_program();
    endtask
endclass

// Resets the core while reset.S loops on I/O stores: right after the loop's first store, so the
// second is in flight when reset rises (io_checker flags any bus activity in reset). After reset
// the first instruction must be at 0; reset.S then passes if RAM kept its contents.
class reset_test extends rv_base_test;
    `uvm_component_utils(reset_test)

    uvm_tlm_analysis_fifo #(io_txn)     io_fifo;
    uvm_tlm_analysis_fifo #(retire_txn) retire_fifo;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        io_fifo     = new("io_fifo", this);
        retire_fifo = new("retire_fifo", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        env.io_agt.ap.connect(io_fifo.analysis_export);
        env.retire_agt.ap.connect(retire_fifo.analysis_export);
    endfunction

    task run_program();
        io_txn     io;
        retire_txn t;
        do io_fifo.get(io); while (!(io.write && io.addr == 32'hC000_0008));
        @(posedge cfg.io_vif.clk);
        cfg.io_vif.reset <= 1'b1;
        `uvm_info("RESET", "reset asserted with a store in flight", UVM_LOW)
        repeat (cfg.reset_cycles) @(posedge cfg.io_vif.clk);
        retire_fifo.flush();
        cfg.io_vif.reset <= 1'b0;
        retire_fifo.get(t);
        if (t.pc !== 0) `uvm_error("RESET", {"first instruction after reset is not at 0: ", t.convert2string()})
        super.run_program();
    endtask
endclass
