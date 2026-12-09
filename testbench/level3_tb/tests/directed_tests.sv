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
