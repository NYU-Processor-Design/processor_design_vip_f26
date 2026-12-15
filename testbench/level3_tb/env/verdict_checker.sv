// Watches I/O stores for the program's verdict: 1 = pass, (n<<1)|1 = failed
// in test n (the riscv-tests convention). done fires on the first verdict.
class verdict_checker extends uvm_subscriber #(io_txn);
    `uvm_component_utils(verdict_checker)

    logic [31:0] verdict_addr = 32'hC000_0000;  // set by the env
    uvm_event    done;
    bit          seen;
    logic [31:0] verdict;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        done = new("done");
    endfunction

    function void write(io_txn t);
        if (seen || !t.write || t.addr !== verdict_addr) return;
        seen    = 1'b1;
        verdict = t.data;
        if (verdict === 32'd1)
            `uvm_info("VERDICT", "program passed", UVM_LOW)
        else
            `uvm_error("VERDICT", $sformatf("program failed: verdict 0x%08h (test #%0d)",
                                            verdict, verdict >> 1))
        done.trigger();
    endfunction

    function void check_phase(uvm_phase phase);
        if (!seen) `uvm_error("VERDICT", "program never wrote a verdict")
    endfunction
endclass
