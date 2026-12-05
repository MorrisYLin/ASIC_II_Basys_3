# Lockstep frequency sweep through the Vivado Hardware Manager.
#
#   1. Program the bitstream + debug probes (.ltx), so both VIOs show up.
#   2. Set the core voltage on the bench supply by hand (VDDRING = VDD_Qn).
#   3. In the Tcl console:   source scripts/lockstep_sweep.tcl
#                            lockstep_sweep Q1 1.00 {150 175 200 225 250} 2000 results.csv
#
# Each frequency: reconfigure the DRP PLL, wait for lock, run <nvec> random vectors
# (golden model vs chip), append one CSV row.  The row keeps raw counts, so the error rate
# is mismatches+timeouts over vectors; the plot script needs nothing else.

proc _vio_with {probe} {
  foreach v [get_hw_vios] {
    if {[llength [get_hw_probes -of_objects $v -filter "NAME =~ *$probe*"]]} { return $v }
  }
  error "no VIO with probe *$probe*"
}
proc _p {vio name} {
  set p [get_hw_probes -of_objects $vio -filter "NAME =~ *$name"]
  if {[llength $p] != 1} { error "probe *$name matched [llength $p] probes" }
  return $p
}
proc _set {vio name val {radix UNSIGNED}} {
  set p [_p $vio $name]
  set_property OUTPUT_VALUE_RADIX $radix $p
  set_property OUTPUT_VALUE $val $p
  commit_hw_vio $vio
}
proc _get {vio name {radix UNSIGNED}} {
  set p [_p $vio $name]
  set_property INPUT_VALUE_RADIX $radix $p
  return [get_property INPUT_VALUE $p]
}

# f = 100 MHz * M / (D * O), VCO = 100 * M / D must be 800..1600 MHz. Returns {M O D}.
proc _pll_ratios {mhz} {
  for {set d 1} {$d <= 8} {incr d} {
    for {set m 8} {$m <= 64} {incr m} {
      set vco [expr {100.0 * $m / $d}]
      if {$vco < 800 || $vco > 1600} continue
      set o [expr {$vco / $mhz}]
      if {abs($o - round($o)) < 1e-9 && round($o) >= 1 && round($o) <= 128} {
        return [list $m [expr {int(round($o))}] $d]
      }
    }
  }
  error "no PLL ratio for $mhz MHz"
}

proc set_core_freq {mhz} {
  set v [_vio_with vio_cfg_start]
  lassign [_pll_ratios $mhz] m o d
  _set $v vio_m_ratio $m; _set $v vio_o_ratio $o; _set $v vio_d_ratio $d
  _set $v vio_cfg_start 0; _set $v vio_cfg_start 1
  after 200
  for {set i 0} {$i < 50} {incr i} {
    refresh_hw_vio $v
    if {[_get $v cfg_done] == 1 && [_get $v pll_locked] == 1} break
    after 100
  }
  _set $v vio_cfg_start 0
  refresh_hw_vio $v
  if {[_get $v cfg_err] == 1} { error "PLL config rejected for $mhz MHz" }
  set meas [expr {[_get $v freq_khz] / 1000.0}]
  return $meas
}

# one lockstep run at the current clock; returns {vec mism tmo biterr first_bad}
proc lockstep_run {nvec {seed 0} {timeout_s 120}} {
  set L [_vio_with vio_lk_run]
  _set $L vio_lk_run 0
  after 50
  _set $L vio_lk_target $nvec
  _set $L vio_lk_seed $seed
  _set $L vio_lk_stop 0
  _set $L vio_lk_run 1
  set t0 [clock seconds]
  while 1 {
    refresh_hw_vio $L
    if {[_get $L lk_finished_s] == 1} break
    if {[clock seconds] - $t0 > $timeout_s} { _set $L vio_lk_run 0; error "lockstep timeout" }
    after 200
  }
  refresh_hw_vio $L
  set r [list [_get $L lk_vec_cnt_s] [_get $L lk_mism_cnt_s] [_get $L lk_tmo_cnt_s] \
              [_get $L lk_bit_err_cnt_s] [_get $L lk_first_bad_s]]
  _set $L vio_lk_run 0
  return $r
}

proc lockstep_sweep {quad volts freqs nvec csv {seed 0}} {
  set new [expr {![file exists $csv]}]
  set f [open $csv a]
  if {$new} { puts $f "quadrant,vcore_V,freq_set_MHz,freq_meas_MHz,vectors,mismatches,timeouts,bit_errors,first_bad_idx_plus1,seed,error_rate" }
  foreach mhz $freqs {
    set meas [set_core_freq $mhz]
    lassign [lockstep_run $nvec $seed] vec mm tmo be fb
    set rate [expr {$vec > 0 ? double($mm + $tmo) / $vec : -1}]
    puts $f "$quad,$volts,$mhz,$meas,$vec,$mm,$tmo,$be,$fb,$seed,$rate"
    flush $f
    puts [format "%s %.2fV %4d MHz (meas %.1f): %d vec, %d mismatch, %d timeout, rate %.4g" $quad $volts $mhz $meas $vec $mm $tmo $rate]
  }
  close $f
}
