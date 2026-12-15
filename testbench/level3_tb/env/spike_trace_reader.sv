// Reads the expected trace written by scripts/spike_trace.py: one retired
// instruction per line, "pc instr rd rd_val kind addr data size" in hex
// (kind 0 none, 1 load, 2 store; size in bytes, stores only).
class spike_trace_reader extends uvm_object;
    `uvm_object_utils(spike_trace_reader)

    string       path;
    int          fd;
    int unsigned n_read;

    function new(string name = "spike_trace_reader");
        super.new(name);
    endfunction

    function bit open(string p);
        path = p;
        fd   = $fopen(p, "r");
        return fd != 0;
    endfunction

    // the next expected instruction; returns 0 at the end of the trace
    function bit next(output retire_txn t);
        logic [31:0] pc, instr, rd, rd_val, kind, addr, data, size;
        t = null;
        if (fd == 0 || $feof(fd)) return 0;
        if ($fscanf(fd, "%h %h %h %h %h %h %h %h\n", pc, instr, rd, rd_val, kind, addr, data, size) != 8)
            return 0;
        t           = retire_txn::type_id::create("spike");
        t.pc        = pc;
        t.instr     = instr;
        t.rd_we     = rd != 0;
        t.rd        = rd[4:0];
        t.rd_val    = rd_val;
        t.mem_re    = kind == 1;
        t.mem_we    = kind == 2;
        t.mem_addr  = addr;
        t.mem_wdata = data;
        t.mem_size  = size == 4 ? 2'd2 : size == 2 ? 2'd1 : 2'd0;
        n_read++;
        return 1;
    endfunction
endclass
