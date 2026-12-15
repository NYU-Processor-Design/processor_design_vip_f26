// Memory map, as in top's parameters: 16 KiB of RAM at 0x1000_0000, I/O wherever addr[31:24] is 0xC0
typedef enum { RGN_RAM, RGN_IO, RGN_UNMAPPED } rv_region_e;

function automatic rv_region_e rv_region(logic [31:0] addr);
    if (addr[31:24] == 8'hC0)                           return RGN_IO;
    if (addr >= 32'h1000_0000 && addr < 32'h1000_4000)  return RGN_RAM;
    return RGN_UNMAPPED;
endfunction

// Settings for one run: interfaces from tb_top, the rest from plusargs.
class rv_cfg extends uvm_object;
    `uvm_object_utils(rv_cfg)

    virtual io_if     io_vif;
    virtual retire_if retire_vif;

    string       imem;                  // +imem=<instr.mem>  (loaded by tb_top)
    string       dmem;                  // +dmem=<data.mem>
    string       spike_trace;           // +spike_trace=<spike.trace>; empty = no Spike check
    int unsigned reset_cycles = 4;
    int unsigned max_cycles   = 200_000; // +max_cycles=N
    logic [31:0] verdict_addr = 32'hC000_0000;

    function new(string name = "rv_cfg");
        super.new(name);
    endfunction

    function void from_plusargs();
        void'($value$plusargs("imem=%s", imem));
        void'($value$plusargs("dmem=%s", dmem));
        void'($value$plusargs("spike_trace=%s", spike_trace));
        void'($value$plusargs("max_cycles=%d", max_cycles));
    endfunction
endclass
