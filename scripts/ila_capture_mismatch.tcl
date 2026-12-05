# Arms the ILA on the lockstep mismatch pulse and captures the failing vector.
#   source scripts/lockstep_sweep.tcl; source scripts/ila_capture_mismatch.tcl
#   capture_mismatch 200 mismatch.csv          ;# core clock in MHz, output CSV
# The ILA runs at 200 MHz, so keep the core clock <= 50 MHz for a clean capture (A.5 / Lab 2:
# ILA clock >= 2x, 4x preferred). probe3 carries the lockstep debug bus while the tester is
# active: bit0 mism_pulse, bit1 tmo_pulse, bit2 halted, bit3 busy, bit4 finished, bit5 encdec,
# bit6 req toggle, bit7 ack toggle, [11:8] state, [19:12] vec_cnt[7:0], [35:20] differing bytes.
proc capture_mismatch {mhz csv {stop 1}} {
  set ila [lindex [get_hw_ilas] 0]
  set_core_freq $mhz
  set L [_vio_with vio_lk_run]
  _set $L vio_lk_run 0; after 100
  _set $L vio_lk_stop $stop
  _set $L vio_lk_target 0
  # trigger: probe3[0] rising edge, position the trigger in the middle of the window
  set p3 [get_hw_probes -of_objects $ila -filter {NAME =~ *ila_auto*}]
  if {[llength $p3] != 1} { error "ILA probe3 not found: [get_property NAME [get_hw_probes -of_objects $ila]]" }
  set_property TRIGGER_COMPARE_VALUE {eq42'bXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXR} [get_hw_probes $p3 -of_objects $ila]
  set_property CONTROL.TRIGGER_POSITION 4096 $ila
  set_property CONTROL.DATA_DEPTH 8192 $ila
  run_hw_ila $ila
  _set $L vio_lk_run 1
  wait_on_hw_ila -timeout 120 $ila
  _set $L vio_lk_run 0
  display_hw_ila_data [upload_hw_ila_data $ila]
  write_hw_ila_data -csv_file $csv -force [current_hw_ila_data]
  puts "ILA capture written to $csv"
}
