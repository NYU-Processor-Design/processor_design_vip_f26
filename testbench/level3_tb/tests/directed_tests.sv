// Directed tests: program <name>.S in programs/ runs with test <name>_test.
// These need nothing beyond running the program; the env's checkers do the rest.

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
