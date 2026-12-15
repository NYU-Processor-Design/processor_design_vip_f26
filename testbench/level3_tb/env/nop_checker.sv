// Undefined encodings, ECALL, EBREAK and FENCE run as NOPs: no register write and no memory access.
class nop_checker extends uvm_subscriber #(retire_txn);
    `uvm_component_utils(nop_checker)

    int unsigned n_checked;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void write(retire_txn t);
        if (rv_decode(t.instr) != UNKNOWN) return;
        n_checked++;
        if (t.rd_we !== 1'b0)
            `uvm_error("NOP", {"undefined instruction asserted a register write: ", t.convert2string()})
        if (t.mem_we !== 1'b0 || t.mem_re !== 1'b0)
            `uvm_error("NOP", {"undefined instruction accessed memory: ", t.convert2string()})
    endfunction

    function void report_phase(uvm_phase phase);
        if (n_checked > 0)
            `uvm_info("NOP", $sformatf("%0d undefined or system instructions checked", n_checked), UVM_LOW)
    endfunction
endclass
