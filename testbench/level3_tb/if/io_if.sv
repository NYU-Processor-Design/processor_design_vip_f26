// The core's ports, plus the I/O register bank that answers its I/O reads.
// The bank lives here, not in a class, because a load needs io_rdata in the
// same cycle and a class can't respond in zero time.
interface io_if (input logic clk);
    logic        reset = 1'b1;          // driven by the test
    logic [31:0] addr, wdata, rdata;
    logic        we, re;

    logic [31:0] regs [16] = '{default: '0};
    assign rdata = regs[addr[5:2]];
    always @(posedge clk) if (we) regs[addr[5:2]] <= wdata;
endinterface
