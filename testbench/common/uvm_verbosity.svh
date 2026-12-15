// +verbosity=NONE|LOW|MEDIUM|HIGH|FULL|DEBUG for the UVM testbenches;
// +UVM_VERBOSITY needs UVM's C library. Include inside a package that imports uvm_pkg.
function automatic void apply_verbosity_plusarg();
    string v;
    uvm_verbosity level;
    if (!$value$plusargs("verbosity=%s", v)) return;
    if (uvm_enum_wrapper#(uvm_verbosity)::from_name({"UVM_", v}, level))
        uvm_root::get().set_report_verbosity_level_hier(level);
    else
        `uvm_warning("VERBOSITY", {"unknown +verbosity=", v})
endfunction
