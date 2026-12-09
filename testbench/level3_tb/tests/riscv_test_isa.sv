// Runs one riscv-tests image (+imem/+dmem) to its verdict.
class riscv_test_isa extends rv_base_test;
    `uvm_component_utils(riscv_test_isa)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

// Runs one random program from scripts/gen_random.py. The program checks nothing itself;
// the Spike scoreboard checks every instruction.
class random_test extends rv_base_test;
    `uvm_component_utils(random_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

// Checks the fail path: must end in TEST FAILED and a nonzero exit.
class error_test extends riscv_test_isa;
    `uvm_component_utils(error_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task run_program();
        super.run_program();
        `uvm_error("FORCED", "deliberate error from error_test")
    endtask
endclass
