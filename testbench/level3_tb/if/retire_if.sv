// One retired instruction. Single-cycle core: every cycle out of reset
// retires exactly one, and pc/instr line up in the same cycle.
// tb_top assigns these from DUT internals.
interface retire_if (input logic clk);
    logic        valid;
    logic [31:0] pc, instr, next_pc;
    logic [31:0] rs1_val, rs2_val;
    logic        rd_we;
    logic [4:0]  rd;
    logic [31:0] rd_val;
    logic        mem_we, mem_re;        // RAM or I/O
    logic [31:0] mem_addr, mem_wdata;
    logic [1:0]  mem_size;
endinterface
