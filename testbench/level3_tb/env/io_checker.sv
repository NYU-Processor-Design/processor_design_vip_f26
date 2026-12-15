`uvm_analysis_imp_decl(_retire)
`uvm_analysis_imp_decl(_io)

// The I/O bus carries exactly what the instructions ask for: SW to I/O is one write of rs2 to rs1 + imm,
// LW from I/O one read, and nothing else reaches the bus (other instructions, RAM and unmapped
// accesses, cycles in reset). LB/LH/LBU/LHU from I/O aren't checked: the spec doesn't say what they do.
// Both monitors sample on the falling edge, so each cycle is compared on the next rising edge.
class io_checker extends uvm_component;
    `uvm_component_utils(io_checker)

    uvm_analysis_imp_retire #(retire_txn, io_checker) retire_export;
    uvm_analysis_imp_io     #(io_txn, io_checker)     io_export;
    virtual io_if vif;

    string       expected[$], seen[$];
    retire_txn   instr;                 // this cycle's instruction; null in reset
    bit          skip;
    int unsigned n_matched;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        retire_export = new("retire_export", this);
        io_export     = new("io_export", this);
    endfunction

    function void write_retire(retire_txn t);
        rv_op_e      op   = rv_decode(t.instr);
        logic [31:0] addr = t.rs1_val + rv_imm(t.instr, rv_format(op));
        instr = t;
        if (rv_region(addr) != RGN_IO) return;
        case (op)
        SW:               expected.push_back($sformatf("write %08h=%08h", addr, t.rs2_val));
        LW:               expected.push_back($sformatf("read %08h", addr));
        LB, LH, LBU, LHU: skip = 1'b1;
        default: ;
        endcase
    endfunction

    function void write_io(io_txn t);
        seen.push_back(t.write ? $sformatf("write %08h=%08h", t.addr, t.data) : $sformatf("read %08h", t.addr));
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(posedge vif.clk);
            compare();
        end
    endtask

    function void check_phase(uvm_phase phase);
        compare();                      // the last cycle, if the run ended before its rising edge
    endfunction

    function void compare();
        string e = list(expected), s = list(seen);
        if (skip) ;
        else if (e != s)
            `uvm_error("BUS", $sformatf("I/O bus doesn't match the instruction\n  instruction: %s\n  expected:    %s\n  bus:         %s",
                instr == null ? "none (in reset)" : instr.convert2string(), e, s))
        else
            n_matched += seen.size();
        expected.delete();
        seen.delete();
        instr = null;
        skip  = 1'b0;
    endfunction

    function string list(string q[$]);
        if (q.size() == 0) return "nothing";
        list = q[0];
        foreach (q[i]) if (i > 0) list = {list, ", ", q[i]};
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("BUS", $sformatf("%0d I/O accesses matched their instructions", n_matched), UVM_LOW)
    endfunction
endclass
