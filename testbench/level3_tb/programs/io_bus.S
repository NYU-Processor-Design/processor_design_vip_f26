# I/O bus: LW returns the values io_bus_test sets, SW writes the register it addresses, SB and SH
# to I/O are ignored, and RAM accesses stay off the bus. io_checker checks the bus side of every access.
# LB/LH from I/O are left out: the spec doesn't say what they do.
#include "riscv_test.h"
#include "test_macros.h"

#define IO 0xC0000000

RVTEST_RV32U
RVTEST_CODE_BEGIN
    li  x1, IO

    # registers 1 and 15, set by io_bus_test
    TEST_CASE(2, x14, 0xdeadbeef, lw x14, 4(x1))
    TEST_CASE(3, x14, 0x80000001, lw x14, 60(x1))

    # a store reads back from the same register, also through a negative offset
    TEST_CASE(4, x14, 0x12345678, li x2, 0x12345678; sw x2, 8(x1); lw x14, 8(x1))
    TEST_CASE(5, x14, 0x0badf00d, addi x3, x1, 16; li x2, 0x0badf00d; sw x2, -4(x3); lw x14, 12(x1))

    # byte and halfword stores to I/O change nothing
    TEST_CASE(6, x14, 0x12345678, li x2, -1; sb x2, 8(x1); lw x14, 8(x1))
    TEST_CASE(7, x14, 0x12345678, li x2, -1; sh x2, 10(x1); lw x14, 8(x1))

    # a RAM store and load don't appear on the bus
    TEST_CASE(8, x14, 0x5a5a5a5a, li x3, 0x10000000; li x2, 0x5a5a5a5a; sw x2, 0(x3); lw x14, 0(x3))

    TEST_PASSFAIL

RVTEST_CODE_END

    .data
RVTEST_DATA_BEGIN
RVTEST_DATA_END
