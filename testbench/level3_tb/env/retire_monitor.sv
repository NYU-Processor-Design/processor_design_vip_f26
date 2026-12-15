// Sends one retire_txn per retired instruction. Samples on the falling edge,
// when the current instruction's signals have settled.
class retire_monitor extends uvm_monitor;
    `uvm_component_utils(retire_monitor)

    uvm_analysis_port #(retire_txn) ap;
    virtual retire_if vif;              // set by the agent
    int unsigned      n_retired;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
    endfunction

    task run_phase(uvm_phase phase);
        forever begin
            @(negedge vif.clk);
            if (vif.valid) begin
                retire_txn t = retire_txn::type_id::create("t");
                t.pc        = vif.pc;
                t.instr     = vif.instr;
                t.next_pc   = vif.next_pc;
                t.rs1_val   = vif.rs1_val;
                t.rs2_val   = vif.rs2_val;
                t.rd_we     = vif.rd_we;
                t.rd        = vif.rd;
                t.rd_val    = vif.rd_val;
                t.mem_we    = vif.mem_we;
                t.mem_re    = vif.mem_re;
                t.mem_addr  = vif.mem_addr;
                t.mem_wdata = vif.mem_wdata;
                t.mem_size  = vif.mem_size;
                n_retired++;
                `uvm_info("RETIRE", t.convert2string(), UVM_HIGH)
                ap.write(t);
            end
        end
    endtask

    function void report_phase(uvm_phase phase);
        `uvm_info("RETIRE", $sformatf("%0d instructions retired", n_retired), UVM_LOW)
    endfunction
endclass
