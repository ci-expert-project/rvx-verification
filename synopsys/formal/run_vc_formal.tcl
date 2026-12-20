# ==============================================================================
# Formal Property Verification (VC Formal / SVA) - RVX modules
# ==============================================================================
# Run via ./scripts/run_formal.sh, or from synopsys/formal:
#   vc_static_shell -fml_ultra -f run_vc_formal.tcl
# (-fml_ultra is required: the CADMICRO license server only has legacy features)
#
# Environment (all optional):
#   VCF_DUT     module to verify (default rvx_core). Reads <dut>_formal.f; the
#               checker must be bound as u_<dut>_sva.
#   VCF_FILELIST filelist to read (default <dut>_formal.f)
#   VCF_REPORT  report file (default property_report.rpt)
#   VCF_TAG     suffix for the formal core files (default empty)
#   VCF_TRACE_DIR directory for optional counterexample traces (default traces)
# ==============================================================================

set dut    rvx_core
set filelist "${dut}_formal.f"
set report property_report.rpt
set tag    ""
if {[info exists ::env(VCF_DUT)]}    { set dut    $::env(VCF_DUT) }
set filelist "${dut}_formal.f"
if {[info exists ::env(VCF_FILELIST)]} { set filelist $::env(VCF_FILELIST) }
if {[info exists ::env(VCF_REPORT)]} { set report $::env(VCF_REPORT) }
if {[info exists ::env(VCF_TAG)]}    { set tag    $::env(VCF_TAG) }
puts "NOTE: DUT = $dut, filelist = $filelist, report = $report"

set_fml_appmode FPV

# 1. Read RTL + SVA checker (bound into the DUT)
#    VCF_ASSUME_BUG4_FIXED=1 -> enables asm_bug4_fixed in the rvx_core checker,
#    which hides the known Bug 4 so it does not mask other results
set vcs_opts "-f $filelist"
if {[info exists ::env(VCF_ASSUME_BUG4_FIXED)]} {
  append vcs_opts " +define+ASSUME_BUG4_FIXED"
  puts "NOTE: ASSUME_BUG4_FIXED enabled (Bug 4 scenario excluded by assumption)"
}
read_file -top $dut -format sverilog -sva -vcs $vcs_opts

# 2. Clock and reset (all RVX modules use clock and an active-high reset)
create_clock clock -period 100
create_reset reset -sense high

# 3. Initialize the design from reset
sim_run -stable
sim_save_reset

# 4. Prove all assertions and covers
check_fv -block

# 5. Reports
report_fv -list > $report
report_fv -verbose >> $report

# 6. Optional: save counterexample FSDBs (no GUI needed)
#    VCF_TRACE_PROPS="ast_a ast_b" -> traces/<prop>.fsdb
if {[info exists ::env(VCF_TRACE_PROPS)]} {
  set trace_dir traces
  if {[info exists ::env(VCF_TRACE_DIR)]} { set trace_dir $::env(VCF_TRACE_DIR) }
  file mkdir $trace_dir
  foreach p $::env(VCF_TRACE_PROPS) {
    # catch: a bad property name must not stop the script before 'quit'
    if {[catch {fv_trace_save -include_reset_cycle -property "$dut.u_${dut}_sva.$p" -fsdb_file [file normalize $trace_dir/$p.fsdb]}]} {
      puts "WARNING: no trace saved for '$p' (check the property name in $report)"
    }
  }
}

# 7. Optional: formal core (which DUT registers the proven properties rely on)
#    VCF_FORMAL_CORE=1 -> formal_core<tag>.rpt, formal_core_uncovered<tag>.txt,
#                         formal_core_total<tag>.txt (total DUT flop bits)
if {[info exists ::env(VCF_FORMAL_CORE)]} {
  compute_formal_core -block
  redirect -file formal_core${tag}.rpt {
    report_formal_core -property [get_props -status {proven}] -verbose -bit
  }
  set fh [open formal_core_uncovered${tag}.txt w]
  foreach_in_collection r [get_formal_core -complement -registers] {
    puts $fh [get_object_name $r]
  }
  close $fh
  set fh [open formal_core_total${tag}.txt w]
  puts $fh [sizeof_collection [get_sequentials]]
  close $fh
}

if {![info exists ::env(VCF_GUI)]} {
  quit
}
