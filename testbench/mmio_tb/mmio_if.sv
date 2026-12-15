// The FPro bus into fpro_mmio_sys, plus the GPIO input pins the tests drive.
interface mmio_if (input logic clk);
    logic        reset;
    logic        cs, wr, rd;
    logic [20:0] addr;              // word address: [10:5] slot, [4:0] register
    logic [31:0] wr_data, rd_data;
    logic [7:0]  gpio_in;           // {buttons, switches}
endinterface
