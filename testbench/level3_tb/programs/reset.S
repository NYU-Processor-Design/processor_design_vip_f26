# Reset in the middle of a program. The first pass marks a RAM word and loops on stores to
# I/O register 2; reset_test resets the core during the loop, with a store in flight, which must not
# reach the bus. After reset the core starts again at 0, finds the mark (RAM keeps its contents) and passes.
#include "riscv_test.h"
#include "test_macros.h"

#define IO 0xC0000000

RVTEST_RV32U
RVTEST_CODE_BEGIN
    la      x1, mark
    lw      x2, 0(x1)
    bnez    x2, restarted
    li      x2, 1
    sw      x2, 0(x1)
    li      x3, IO
    li      x4, 0x0000beef
loop:
    sw      x4, 8(x3)
    sw      x4, 8(x3)
    sw      x4, 8(x3)
    sw      x4, 8(x3)
    j       loop
restarted:
    RVTEST_PASS

RVTEST_CODE_END

    .data
RVTEST_DATA_BEGIN
mark: .word 0
RVTEST_DATA_END
