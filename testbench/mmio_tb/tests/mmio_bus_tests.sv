// Writes to one register, slot or offset change nothing else, and reads change nothing:
// random values into every plain register, junk into unused slots and undefined offsets,
// every register read back twice, and everything checked against the model.
class mmio_isolation_test extends mmio_base_test;
    `uvm_component_utils(mmio_isolation_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uvm_reg      regs[$];
        uvm_status_e st;
        logic [31:0] d;
        env.regmodel.get_registers(regs);
        repeat (3) begin
            regs.shuffle();
            foreach (regs[i])
                if (!side_effects(regs[i])) regs[i].write(st, $urandom());
            for (int n = 1; n < 64; n++)
                for (int r = 0; r < 32; r++)
                    if (reg_at(n, r) == null && (modelled(n) || r inside {0, 1, 31})) begin
                        d = $urandom();
                        access(1, word(n, r), d);
                    end
            repeat (2) foreach (regs[i]) regs[i].mirror(st, UVM_CHECK);
        end
        env.regmodel.mirror(st, UVM_CHECK);
    endtask
endclass

// Each slot answers only at its own addresses: slots without a core read FFFF_FFFF,
// undefined offsets in a core's slot read 0, and writes without mmio_cs change nothing.
class mmio_decode_test extends mmio_base_test;
    `uvm_component_utils(mmio_decode_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    task body();
        uvm_status_e st;
        logic [31:0] d, exp;
        for (int n = 0; n < 64; n++) begin
            if (n == `S0_SYS_TIMER && !modelled(n)) continue;   // the placeholder until the timer is connected
            for (int r = 0; r < 32; r++) begin
                if (reg_at(n, r) != null) continue;             // the model checks those
                exp = modelled(n) ? 32'h0 : `FPRO_UNUSED_RD;
                access(0, word(n, r), d);
                if (d !== exp)
                    `uvm_error("DECODE", $sformatf("slot %0d reg %0d reads %08h, expected %08h (%s)", n, r, d, exp,
                                                   modelled(n) ? "undefined offset" : "no core in this slot"))
            end
        end
        for (int n = 1; n < 64; n++)
            if (modelled(n))
                for (int r = 0; r < 32; r++) begin
                    d = 32'hFFFF_FFFF;
                    access(1, word(n, r), d, 0);
                end
        env.regmodel.mirror(st, UVM_CHECK);
    endtask
endclass
