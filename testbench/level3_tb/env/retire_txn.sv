// One retired instruction. logic, not bit, so an X from the DUT stays visible.
class retire_txn extends uvm_sequence_item;
    `uvm_object_utils(retire_txn)

    logic [31:0] pc, instr, next_pc;
    logic [31:0] rs1_val, rs2_val;
    logic        rd_we;
    logic [4:0]  rd;
    logic [31:0] rd_val;
    logic        mem_we, mem_re;        // RAM or I/O
    logic [31:0] mem_addr, mem_wdata;
    logic [1:0]  mem_size;

    function new(string name = "retire_txn");
        super.new(name);
    endfunction

    function string convert2string();
        string s = $sformatf("pc=%08h %08h %s ", pc, instr, rv_disasm(instr));
        if (rd_we && rd != 0) s = {s, $sformatf(" x%0d=%08h", rd, rd_val)};
        if (mem_we)           s = {s, $sformatf(" st[%08h]=%08h size=%0d", mem_addr, mem_wdata, mem_size)};
        if (mem_re)           s = {s, $sformatf(" ld[%08h]", mem_addr)};
        return s;
    endfunction
endclass
