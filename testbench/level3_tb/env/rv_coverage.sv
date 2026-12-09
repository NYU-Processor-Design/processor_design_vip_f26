// Functional coverage of retired instructions, along the lines of riscv-dv's instruction cover groups.
// Each covergroup is sampled only for the instructions it applies to, so every bin is reachable.
// Crossed coverpoints name every bin: Verilator collapses a bin array (bins b[]) that is crossed into one bin.
typedef enum { V_ZERO, V_ONE, V_MINUS1, V_MAXPOS, V_MINNEG, V_POS, V_NEG } rv_val_e;

// corner class of a sign-extended value that is `width` bits wide
function automatic rv_val_e rv_val_class(logic [31:0] v, int width = 32);
    logic [31:0] maxpos = (32'd1 << (width - 1)) - 1;
    if (v == 0)            return V_ZERO;
    if (v == 1)            return V_ONE;
    if (v == '1)           return V_MINUS1;
    if (v == maxpos)       return V_MAXPOS;
    if (v == ~maxpos)      return V_MINNEG;
    return v[31] ? V_NEG : V_POS;
endfunction

// how two operands compare; the last two are where signed and unsigned comparison disagree
typedef enum { R_EQ, R_LT, R_GT, R_LT_S_GT_U, R_GT_S_LT_U } rv_rel_e;

function automatic rv_rel_e rv_relation(logic [31:0] a, logic [31:0] b);
    if (a == b) return R_EQ;
    if ($signed(a) < $signed(b)) return a < b ? R_LT : R_LT_S_GT_U;
    return a > b ? R_GT : R_GT_S_LT_U;
endfunction

// what kind of NOP an UNKNOWN instruction is
typedef enum { N_UNDEFINED, N_ECALL, N_EBREAK, N_FENCE, N_FENCE_I, N_SYSTEM } rv_nop_e;

function automatic rv_nop_e rv_nop_kind(logic [31:0] i);
    if (i == 32'h0000_0073)                 return N_ECALL;
    if (i == 32'h0010_0073)                 return N_EBREAK;
    if (i[6:0] == 7'b0001111)               return i[14:12] == 3'b001 ? N_FENCE_I : N_FENCE;
    if (i[6:0] == 7'b1110011)               return N_SYSTEM;
    return N_UNDEFINED;
endfunction

class rv_coverage extends uvm_subscriber #(retire_txn);
    `uvm_component_utils(rv_coverage)

    rv_op_e     op;
    logic [4:0] rd, rs1, rs2, shamt;
    bit         has_rd, has_rs1, has_rs2;
    rv_val_e    a, b;               // rs1, and rs2 or the immediate
    rv_rel_e    rel;
    logic [31:0] imm, target, addr;
    bit         back, link, lsb, msb, store, top;
    rv_region_e rgn;
    rv_nop_e    nop;

    covergroup cg_op;
        cp_op: coverpoint op { bins op[] = {[LUI:AND]}; }
    endgroup

    covergroup cg_nop;
        cp_nop: coverpoint nop {
            bins undefined = {N_UNDEFINED}; bins ecall = {N_ECALL}; bins ebreak = {N_EBREAK};
            bins fence = {N_FENCE}; bins fence_i = {N_FENCE_I}; bins system = {N_SYSTEM};
        }
    endgroup

    covergroup cg_reg;
        cp_rd:  coverpoint rd  iff (has_rd)  { bins x[] = {[0:31]}; }
        cp_rs1: coverpoint rs1 iff (has_rs1) { bins x[] = {[0:31]}; }
        cp_rs2: coverpoint rs2 iff (has_rs2) { bins x[] = {[0:31]}; }
        cp_rd_eq_rs1:  coverpoint rd == rs1  iff (has_rd && has_rs1)  { bins diff = {0}; bins same = {1}; }
        cp_rs1_eq_rs2: coverpoint rs1 == rs2 iff (has_rs1 && has_rs2) { bins diff = {0}; bins same = {1}; }
    endgroup

    covergroup cg_alu;
        cp_op: coverpoint op {
            bins addi = {ADDI}; bins slti = {SLTI}; bins sltiu = {SLTIU}; bins xori = {XORI}; bins ori = {ORI}; bins andi = {ANDI};
            bins add = {ADD}; bins sub = {SUB}; bins slt = {SLT}; bins sltu = {SLTU}; bins xor_ = {XOR}; bins or_ = {OR}; bins and_ = {AND};
        }
        cp_a:  coverpoint a { bins zero = {V_ZERO}; bins one = {V_ONE}; bins minus1 = {V_MINUS1}; bins maxpos = {V_MAXPOS}; bins minneg = {V_MINNEG}; bins pos = {V_POS}; bins neg = {V_NEG}; }
        cp_b:  coverpoint b { bins zero = {V_ZERO}; bins one = {V_ONE}; bins minus1 = {V_MINUS1}; bins maxpos = {V_MAXPOS}; bins minneg = {V_MINNEG}; bins pos = {V_POS}; bins neg = {V_NEG}; }
        x_a:   cross cp_op, cp_a;
        x_b:   cross cp_op, cp_b;
    endgroup

    covergroup cg_shift;
        cp_op:    coverpoint op { bins slli = {SLLI}; bins srli = {SRLI}; bins srai = {SRAI}; bins sll = {SLL}; bins srl = {SRL}; bins sra = {SRA}; }
        cp_a:     coverpoint a { bins zero = {V_ZERO}; bins one = {V_ONE}; bins minus1 = {V_MINUS1}; bins maxpos = {V_MAXPOS}; bins minneg = {V_MINNEG}; bins pos = {V_POS}; bins neg = {V_NEG}; }
        cp_shamt: coverpoint shamt { bins zero = {0}; bins one = {1}; bins mid = {[2:30]}; bins max = {31}; }
        x_a:      cross cp_op, cp_a;
        x_shamt:  cross cp_op, cp_shamt;
    endgroup

    covergroup cg_upper;
        cp_op:  coverpoint op { bins lui = {LUI}; bins auipc = {AUIPC}; }
        cp_top: coverpoint top { bins zero = {0}; bins one = {1}; }   // top bit of the immediate
        x_top:  cross cp_op, cp_top;
    endgroup

    covergroup cg_cmp;
        cp_op:  coverpoint op {
            bins slti = {SLTI}; bins sltiu = {SLTIU}; bins slt = {SLT}; bins sltu = {SLTU};
            bins beq = {BEQ}; bins bne = {BNE}; bins blt = {BLT}; bins bge = {BGE}; bins bltu = {BLTU}; bins bgeu = {BGEU};
        }
        cp_rel: coverpoint rel { bins eq = {R_EQ}; bins lt = {R_LT}; bins gt = {R_GT}; bins lt_s_gt_u = {R_LT_S_GT_U}; bins gt_s_lt_u = {R_GT_S_LT_U}; }
        x_rel:  cross cp_op, cp_rel;
    endgroup

    covergroup cg_branch;
        cp_op:  coverpoint op { bins beq = {BEQ}; bins bne = {BNE}; bins blt = {BLT}; bins bge = {BGE}; bins bltu = {BLTU}; bins bgeu = {BGEU}; }
        cp_dir: coverpoint back { bins fwd = {0}; bins back = {1}; }
        x_dir:  cross cp_op, cp_dir;
    endgroup

    covergroup cg_jump;
        cp_op:   coverpoint op { bins jal = {JAL}; bins jalr = {JALR}; }
        cp_dir:  coverpoint back { bins fwd = {0}; bins back = {1}; }
        cp_link: coverpoint link { bins no_link = {0}; bins link = {1}; }
        cp_lsb:  coverpoint lsb iff (op == JALR) { bins clear = {0}; bins set = {1}; }   // jalr drops bit 0
        x_dir:   cross cp_op, cp_dir;
        x_link:  cross cp_op, cp_link;
    endgroup

    covergroup cg_mem;
        cp_op:     coverpoint op {
            bins lb = {LB}; bins lh = {LH}; bins lw = {LW}; bins lbu = {LBU}; bins lhu = {LHU};
            bins sb = {SB}; bins sh = {SH}; bins sw = {SW};
        }
        cp_imm:    coverpoint b { bins neg = {V_NEG, V_MINUS1, V_MINNEG}; bins zero = {V_ZERO}; bins pos = {V_POS, V_ONE, V_MAXPOS}; }
        cp_store:  coverpoint store { bins load = {0}; bins store = {1}; }
        cp_region: coverpoint rgn { bins ram = {RGN_RAM}; bins io = {RGN_IO}; bins unmapped = {RGN_UNMAPPED}; }
        cp_io:     coverpoint op iff (rgn == RGN_IO) { bins lw = {LW}; bins sw = {SW}; bins sb = {SB}; bins sh = {SH}; }   // SB, SH: ignored
        x_region:  cross cp_store, cp_region;
        x_imm:     cross cp_op, cp_imm;
    endgroup

    // byte and halfword accesses at every aligned offset
    covergroup cg_mem_byte;
        cp_op:  coverpoint op { bins lb = {LB}; bins lbu = {LBU}; bins sb = {SB}; }
        cp_off: coverpoint addr[1:0] { bins o0 = {0}; bins o1 = {1}; bins o2 = {2}; bins o3 = {3}; }
        x_off:  cross cp_op, cp_off;
    endgroup

    covergroup cg_mem_half;
        cp_op:  coverpoint op { bins lh = {LH}; bins lhu = {LHU}; bins sh = {SH}; }
        cp_off: coverpoint addr[1:0] { bins o0 = {0}; bins o2 = {2}; }
        x_off:  cross cp_op, cp_off;
    endgroup

    // sign and zero extension: top bit of the loaded byte or halfword
    covergroup cg_load_ext;
        cp_op:  coverpoint op { bins lb = {LB}; bins lh = {LH}; bins lbu = {LBU}; bins lhu = {LHU}; }
        cp_msb: coverpoint msb { bins zero = {0}; bins one = {1}; }
        x_msb:  cross cp_op, cp_msb;
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        cg_op = new();
        cg_nop = new();
        cg_reg = new();
        cg_alu = new();
        cg_shift = new();
        cg_upper = new();
        cg_cmp = new();
        cg_branch = new();
        cg_jump = new();
        cg_mem = new();
        cg_mem_byte = new();
        cg_mem_half = new();
        cg_load_ext = new();
    endfunction

    function void write(retire_txn t);
        rv_fmt_e fmt;
        op  = rv_decode(t.instr);
        if (op == UNKNOWN) begin
            nop = rv_nop_kind(t.instr);
            cg_nop.sample();
            return;
        end
        fmt = rv_format(op);
        rd  = t.instr[11:7];
        rs1 = t.instr[19:15];
        rs2 = t.instr[24:20];
        has_rd  = fmt inside {FMT_R, FMT_I, FMT_U, FMT_J};
        has_rs1 = fmt inside {FMT_R, FMT_I, FMT_S, FMT_B};
        has_rs2 = fmt inside {FMT_R, FMT_S, FMT_B};
        a = rv_val_class(t.rs1_val);
        b = fmt == FMT_R ? rv_val_class(t.rs2_val) : rv_val_class(rv_imm(t.instr, fmt), 12);
        shamt = fmt == FMT_R ? t.rs2_val[4:0] : rs2;
        imm   = rv_imm(t.instr, fmt);
        rel   = rv_relation(t.rs1_val, fmt == FMT_R || fmt == FMT_B ? t.rs2_val : imm);
        target = op == JALR ? t.rs1_val + imm : t.pc + imm;
        back  = $signed(target - t.pc) < 0;
        link  = rd != 0;
        lsb   = target[0];
        addr  = t.rs1_val + imm;
        rgn   = rv_region(addr);
        store = fmt == FMT_S;
        msb   = op inside {LB, LBU} ? t.rd_val[7] : t.rd_val[15];
        top   = t.instr[31];
        cg_op.sample();
        cg_reg.sample();
        if (op inside {ADDI, SLTI, SLTIU, XORI, ORI, ANDI, ADD, SUB, SLT, SLTU, XOR, OR, AND}) cg_alu.sample();
        if (op inside {SLLI, SRLI, SRAI, SLL, SRL, SRA}) cg_shift.sample();
        if (fmt == FMT_U) cg_upper.sample();
        if (op inside {SLTI, SLTIU, SLT, SLTU} || fmt == FMT_B) cg_cmp.sample();
        if (fmt == FMT_B) cg_branch.sample();
        if (op inside {JAL, JALR}) cg_jump.sample();
        if (op inside {[LB:SW]}) cg_mem.sample();
        if (op inside {LB, LBU, SB}) cg_mem_byte.sample();
        if (op inside {LH, LHU, SH}) cg_mem_half.sample();
        if (op inside {LB, LH, LBU, LHU}) cg_load_ext.sample();
    endfunction

    function void report_phase(uvm_phase phase);
`ifndef VERILATOR   // Verilator's get_coverage() always returns 0; use make l3-cov instead
        `uvm_info("COV", $sformatf("op %0.1f%%  nop %0.1f%%  reg %0.1f%%  alu %0.1f%%  shift %0.1f%%  upper %0.1f%%  cmp %0.1f%%  branch %0.1f%%  jump %0.1f%%  mem %0.1f%% %0.1f%% %0.1f%% %0.1f%%",
            cg_op.get_coverage(), cg_nop.get_coverage(), cg_reg.get_coverage(), cg_alu.get_coverage(), cg_shift.get_coverage(),
            cg_upper.get_coverage(), cg_cmp.get_coverage(), cg_branch.get_coverage(), cg_jump.get_coverage(), cg_mem.get_coverage(),
            cg_mem_byte.get_coverage(), cg_mem_half.get_coverage(), cg_load_ext.get_coverage()), UVM_LOW)
`endif
    endfunction
endclass
