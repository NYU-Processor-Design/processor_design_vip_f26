# Memory-map edges: the first and last RAM word, one word past each end, and unmapped regions.
# Unmapped loads read 0 and unmapped stores change nothing, in particular not the RAM word they
# would alias to if only the low address bits were decoded; io_checker sees that none reach I/O.
#include "riscv_test.h"
#include "test_macros.h"

#define RAM     0x10000000
#define RAM_END 0x10004000
#define FIRST   0x11223344
#define LAST    0x55667788
#define JUNK    0xdeadbeef
#define STORE_JUNK(addr) li x1, addr; li x2, JUNK; sw x2, 0(x1)

RVTEST_RV32U
RVTEST_CODE_BEGIN

    # first and last RAM word, and the last byte
    TEST_CASE(2, x14, FIRST, li x1, RAM; li x2, FIRST; sw x2, 0(x1); lw x14, 0(x1))
    TEST_CASE(3, x14, LAST,  li x1, RAM_END-4; li x2, LAST; sw x2, 0(x1); lw x14, 0(x1))
    TEST_CASE(4, x14, 0xab,  li x1, RAM_END-1; li x2, 0xab; sb x2, 0(x1); lbu x14, 0(x1))
    TEST_CASE(5, x14, 0xab667788, li x1, RAM_END-4; lw x14, 0(x1))

    # one word past the end reads 0 and doesn't wrap to the first word
    TEST_CASE(6, x14, 0, STORE_JUNK(RAM_END); lw x14, 0(x1))
    TEST_CASE(7, x14, FIRST, li x1, RAM; lw x14, 0(x1))

    # one word below RAM reads 0 and doesn't wrap to the last word
    TEST_CASE(8, x14, 0, STORE_JUNK(RAM-4); lw x14, 0(x1))
    TEST_CASE(9, x14, 0xab667788, li x1, RAM_END-4; lw x14, 0(x1))

    # stores further out that alias to the first word in the low bits
    TEST_CASE(10, x14, FIRST, STORE_JUNK(RAM+0x8000); li x1, RAM; lw x14, 0(x1))
    TEST_CASE(11, x14, FIRST, STORE_JUNK(0x30000000); li x1, RAM; lw x14, 0(x1))
    TEST_CASE(12, x14, FIRST, STORE_JUNK(0x00000000); li x1, RAM; lw x14, 0(x1))

    # unmapped loads of every size read 0; instruction memory isn't readable as data
    TEST_CASE(13, x14, 0, li x1, 0x00000000; lw x14, 0(x1))
    TEST_CASE(14, x14, 0, li x1, 0x20000000; lw x14, 0(x1))
    TEST_CASE(15, x14, 0, li x1, 0x80000000; lb x14, 3(x1))
    TEST_CASE(16, x14, 0, li x1, 0xbffffffc; lh x14, 2(x1))
    TEST_CASE(17, x14, 0, li x1, 0xfffffffc; lw x14, 0(x1))

    TEST_PASSFAIL

RVTEST_CODE_END

    .data
RVTEST_DATA_BEGIN
RVTEST_DATA_END
