# Batch build of the Lab 3 + lockstep bonus design (synth, impl, bitstream, reports)
# usage: vivado -mode batch -source scripts/build.tcl -tclargs <repo_root> <build_dir> [emu 0|1]
# emu=1 builds with the chip emulated inside the FPGA (bench check without the PCB)
set root [file normalize [lindex $argv 0]]
set bld  [file normalize [lindex $argv 1]]
set emu  [expr {[llength $argv] > 2 ? [lindex $argv 2] : 0}]
create_project -force lockstep_build $bld -part xc7a35tcpg236-1
set_property target_language Verilog [current_project]
add_files [glob $root/sources_1/new/*.sv $root/sources_1/new/*.v]
if {[string match 202[0-5]* [version -short]]} {
  # repo .xci files come from Vivado 2026.1; older tools rebuild the IPs from Tcl
  source $root/scripts/create_ips_2023.tcl
  add_files $root/sources_1/ip/vio_lockstep/vio_lockstep.xci
} else {
  foreach x [glob $root/sources_1/ip/*/*.xci] { add_files $x }
}
set_property generic "EMU_CHIP=$emu" [get_filesets sources_1]
add_files -fileset constrs_1 [list "$root/constrs_1/imports/Vivado Projects/Basys-3-Master.xdc" $root/constrs_1/new/lab2_timing.xdc]
set_property used_in_synthesis false [get_files lab2_timing.xdc]
add_files -fileset sim_1 [glob $root/sim_1/new/*.sv]
set_property top top [current_fileset]
update_compile_order -fileset sources_1
foreach ip [get_ips] { generate_target all $ip }
launch_runs synth_1 -jobs 8
wait_on_run synth_1
open_run synth_1
report_utilization -file $bld/util_synth.rpt
close_design
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
open_run impl_1
report_utilization    -file $bld/util_impl.rpt
report_timing_summary -file $bld/timing_impl.rpt -max_paths 10
puts "BUILD DONE: $bld"
