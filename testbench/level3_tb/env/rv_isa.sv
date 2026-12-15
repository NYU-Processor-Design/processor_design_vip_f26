// RV32I decoding for coverage and messages; anything outside the 37 instructions the core implements is UNKNOWN
typedef enum {
    LUI, AUIPC, JAL, JALR,
    BEQ, BNE, BLT, BGE, BLTU, BGEU,
    LB, LH, LW, LBU, LHU, SB, SH, SW,
    ADDI, SLTI, SLTIU, XORI, ORI, ANDI, SLLI, SRLI, SRAI,
    ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND,
    UNKNOWN
} rv_op_e;

typedef enum { FMT_R, FMT_I, FMT_S, FMT_B, FMT_U, FMT_J, FMT_NONE } rv_fmt_e;

function automatic rv_op_e rv_decode(logic [31:0] i);
    logic [2:0] f3 = i[14:12];
    logic [6:0] f7 = i[31:25];
    rv_op_e ld[8]  = '{LB, LH, LW, UNKNOWN, LBU, LHU, UNKNOWN, UNKNOWN};
    rv_op_e st[8]  = '{SB, SH, SW, UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN, UNKNOWN};
    rv_op_e br[8]  = '{BEQ, BNE, UNKNOWN, UNKNOWN, BLT, BGE, BLTU, BGEU};
    rv_op_e imm[8] = '{ADDI, SLLI, SLTI, SLTIU, XORI, SRLI, ORI, ANDI};
    rv_op_e reg_[8] = '{ADD, SLL, SLT, SLTU, XOR, SRL, OR, AND};
    case (i[6:0])
    7'b0110111: return LUI;
    7'b0010111: return AUIPC;
    7'b1101111: return JAL;
    7'b1100111: return f3 == 0 ? JALR : UNKNOWN;
    7'b1100011: return br[f3];
    7'b0000011: return ld[f3];
    7'b0100011: return st[f3];
    7'b0010011:
        if (f3 == 3'b001) return f7 == 0 ? SLLI : UNKNOWN;
        else if (f3 == 3'b101) return f7 == 0 ? SRLI : f7 == 7'h20 ? SRAI : UNKNOWN;
        else return imm[f3];
    7'b0110011:
        if (f7 == 0) return reg_[f3];
        else if (f7 == 7'h20 && f3 == 3'b000) return SUB;
        else if (f7 == 7'h20 && f3 == 3'b101) return SRA;
        else return UNKNOWN;
    default: return UNKNOWN;
    endcase
endfunction

function automatic rv_fmt_e rv_format(rv_op_e op);
    case (op)
    LUI, AUIPC:                         return FMT_U;
    JAL:                                return FMT_J;
    BEQ, BNE, BLT, BGE, BLTU, BGEU:     return FMT_B;
    SB, SH, SW:                         return FMT_S;
    ADD, SUB, SLL, SLT, SLTU, XOR, SRL, SRA, OR, AND: return FMT_R;
    UNKNOWN:                            return FMT_NONE;
    default:                            return FMT_I;
    endcase
endfunction

// sign-extended immediate of the instruction's format
function automatic logic [31:0] rv_imm(logic [31:0] i, rv_fmt_e fmt);
    case (fmt)
    FMT_I:   return {{20{i[31]}}, i[31:20]};
    FMT_S:   return {{20{i[31]}}, i[31:25], i[11:7]};
    FMT_B:   return {{19{i[31]}}, i[31], i[7], i[30:25], i[11:8], 1'b0};
    FMT_U:   return {i[31:12], 12'b0};
    FMT_J:   return {{11{i[31]}}, i[31], i[19:12], i[20], i[30:21], 1'b0};
    default: return 0;
    endcase
endfunction

function automatic string rv_disasm(logic [31:0] i);
    rv_op_e op = rv_decode(i);
    rv_fmt_e fmt = rv_format(op);
    int imm = int'(rv_imm(i, fmt));
    string m = op.name().tolower();
    int rd = i[11:7], rs1 = i[19:15], rs2 = i[24:20];
    case (op)
    UNKNOWN:                return "unknown";
    SLLI, SRLI, SRAI:       return $sformatf("%s x%0d, x%0d, %0d", m, rd, rs1, rs2);
    LB, LH, LW, LBU, LHU, JALR: return $sformatf("%s x%0d, %0d(x%0d)", m, rd, imm, rs1);
    default: ;
    endcase
    case (fmt)
    FMT_R:   return $sformatf("%s x%0d, x%0d, x%0d", m, rd, rs1, rs2);
    FMT_I:   return $sformatf("%s x%0d, x%0d, %0d", m, rd, rs1, imm);
    FMT_S:   return $sformatf("%s x%0d, %0d(x%0d)", m, rs2, imm, rs1);
    FMT_B:   return $sformatf("%s x%0d, x%0d, %0d", m, rs1, rs2, imm);
    FMT_U:   return $sformatf("%s x%0d, 0x%0h", m, rd, i[31:12]);
    default: return $sformatf("%s x%0d, %0d", m, rd, imm);
    endcase
endfunction
