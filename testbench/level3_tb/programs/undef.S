# Undefined encodings, ECALL, EBREAK and FENCE must run as NOPs: no register write, no memory or
# I/O access, no jump. Each case names x5 as rd and checks that x5 kept its value; nop_checker
# also checks every one of them for register writes and memory accesses.
# Encodings that differ from a defined instruction only in funct7 bits other than bit 30 are left out:
# control_table.csv decodes those as the defined instruction.
#include "riscv_test.h"
#include "test_macros.h"

#define KEEP 0x55555555
#define WORD 0x12345678
#define TEST_NOP(n, enc)        TEST_CASE(n, x5, KEEP, li x5, KEEP; .word enc)
#define TEST_NOP_RAM(n, enc)    TEST_CASE(n, x9, WORD, li x5, KEEP; .word enc; lw x9, 0(x8))
#define TEST_NOP_BRANCH(n, enc) TEST_CASE(n, x5, KEEP, li x5, KEEP; .word enc; j 1f; j fail; 1:)

RVTEST_RV32U
RVTEST_CODE_BEGIN
    li  x6, 0xC0000004                  # I/O register 1
    la  x8, word                        # a RAM word holding WORD

    TEST_NOP(2, 0x00000000)             # all zeros
    TEST_NOP(3, 0xffffffff)             # all ones
    TEST_NOP(4, 0x00000073)             # ecall
    TEST_NOP(5, 0x00100073)             # ebreak
    TEST_NOP(6, 0x0ff0000f)             # fence
    TEST_NOP(7, 0x0000100f)             # fence.i
    TEST_NOP(8, 0x300292f3)             # csrrw x5, mstatus, x5
    TEST_NOP(9, 0x0000028b)             # custom-0, rd = x5
    TEST_NOP(10, 0x000002fb)            # custom-3, rd = x5

    # loads with an undefined funct3, from I/O: no io_re (nop_checker, io_checker)
    TEST_NOP(11, 0x00033283)            # funct3 3 (ld x5, 0(x6))
    TEST_NOP(12, 0x00036283)            # funct3 6 (lwu)
    TEST_NOP(13, 0x00037283)            # funct3 7

    # stores with an undefined funct3: RAM and I/O keep their values
    TEST_NOP_RAM(14, 0x00543023)        # funct3 3 (sd x5, 0(x8))
    TEST_NOP_RAM(15, 0x00544023)        # funct3 4
    TEST_NOP_RAM(16, 0x00547023)        # funct3 7
    TEST_CASE(17, x9, 0, li x5, KEEP; .word 0x00533023; lw x9, 0(x6))   # sd x5, 0(x6) to I/O

    # branches with an undefined funct3 and offset +8, which would skip to "j fail"
    TEST_NOP_BRANCH(18, 0x00002463)     # funct3 2
    TEST_NOP_BRANCH(19, 0x00003463)     # funct3 3

    # jalr with funct3 1 to fail, linking x5
    TEST_CASE(20, x5, KEEP, li x5, KEEP; la x10, fail; .word 0x000512e7)

    TEST_PASSFAIL

RVTEST_CODE_END

    .data
RVTEST_DATA_BEGIN
word: .word WORD
RVTEST_DATA_END
