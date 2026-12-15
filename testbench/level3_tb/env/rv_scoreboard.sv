// Compares every retired instruction with the next one in Spike's trace.
// Stops at the first mismatch: after it the two runs diverge, and only the
// first wrong instruction is useful.
class rv_scoreboard extends uvm_subscriber #(retire_txn);
    `uvm_component_utils(rv_scoreboard)

    spike_trace_reader spike;           // set by the env; null turns the check off
    int unsigned       n_checked;
    bit                stopped;
    retire_txn         prev;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void write(retire_txn t);
        retire_txn exp;
        string     why;
        if (spike == null || stopped) return;
        if (!spike.next(exp)) begin
            `uvm_error("SB", {"DUT retired an instruction past the end of the Spike trace: ", t.convert2string()})
            stopped = 1'b1;
            return;
        end
        n_checked++;
        why = diff(t, exp);
        if (why != "") begin
            `uvm_error("SB", $sformatf("instruction %0d: %s\n  DUT:      %s\n  Spike:    %s\n  previous: %s",
                n_checked, why, t.convert2string(), exp.convert2string(),
                prev == null ? "(none)" : prev.convert2string()))
            stopped = 1'b1;
        end
        prev = t;
    endfunction

    // "" if the DUT instruction matches Spike's, else what differs
    function string diff(retire_txn d, retire_txn s);
        logic [31:0] mask;
        bit          d_wr = (d.rd_we === 1'b1) && d.rd != 0;   // Spike never logs x0
        if (d.pc !== s.pc)                return "wrong pc";
        if (d.instr !== s.instr)          return "wrong instruction word";
        if (d_wr != s.rd_we)              return d_wr ? "DUT wrote a register, Spike did not"
                                                      : "Spike wrote a register, DUT did not";
        if (d_wr && d.rd !== s.rd)        return "wrong destination register";
        if (d_wr && d.rd_val !== s.rd_val) return "wrong register value";
        if ((d.mem_we === 1'b1) != s.mem_we) return d.mem_we ? "DUT stored, Spike did not"
                                                             : "Spike stored, DUT did not";
        if (s.mem_we) begin
            mask = s.mem_size == 2'd2 ? 32'hFFFF_FFFF : s.mem_size == 2'd1 ? 32'h0000_FFFF : 32'h0000_00FF;
            if (d.mem_addr !== s.mem_addr)           return "wrong store address";
            if (d.mem_size !== s.mem_size)           return "wrong store size";
            if ((d.mem_wdata & mask) !== s.mem_wdata) return "wrong store data";
        end
        if ((d.mem_re === 1'b1) != s.mem_re) return d.mem_re ? "DUT loaded, Spike did not"
                                                             : "Spike loaded, DUT did not";
        if (s.mem_re && d.mem_addr !== s.mem_addr) return "wrong load address";
        return "";
    endfunction

    function void check_phase(uvm_phase phase);
        retire_txn exp;
        if (spike == null || stopped) return;
        if (spike.next(exp))
            `uvm_error("SB", {"run ended before the Spike trace did; next expected: ", exp.convert2string()})
    endfunction

    function void report_phase(uvm_phase phase);
        if (spike == null)
            `uvm_info("SB", "Spike check off (no +spike_trace)", UVM_LOW)
        else if (!stopped)
            `uvm_info("SB", $sformatf("%0d instructions match Spike", n_checked), UVM_LOW)
    endfunction
endclass
