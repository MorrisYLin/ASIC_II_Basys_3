# Bonus: golden-model lockstep testing

Random vectors go to the chip through the scan chain and to an `AES_Comp` golden model on the
FPGA. After every operation the chip's `Dout` is compared with the golden `Dout`. Counters give
vector count, mismatches, handshake timeouts and wrong bits, so error rate can be plotted against
AES clock frequency around the shmoo edge.

## Files

| File | Role |
|---|---|
| `sources_1/new/lockstep_tester.sv` | LFSR vector generator, sequencing, compare, counters (chip clock domain) |
| `sources_1/new/golden_aes.sv` | unmodified `AES_Comp` + request/ack wrapper (fixed 50 MHz clock) |
| `sources_1/new/cdc_sync.sv` | adds `stable_sync` (multi-bit sync that rejects torn reads) |
| `sources_1/new/top.sv` | hooks it up: vector mux, VIO, ILA probe3, LEDs, `EMU_CHIP` parameter |
| `sources_1/ip/vio_lockstep/` | VIO for control and results (`scripts/create_vio_lockstep.tcl` recreates it) |
| `sim_1/new/tb_lockstep.sv` | self-checking testbench |
| `scripts/lockstep_sweep.tcl` | Hardware Manager sweep: set frequency, run N vectors, write CSV |
| `scripts/plot_lockstep.py` | error rate vs frequency, one panel per quadrant, one curve per voltage |
| `scripts/build.tcl`, `scripts/create_ips_2023.tcl` | batch build (see "Vivado version") |

## Architecture

```
 VIO (clk_sys 100 MHz)                 clk_core (swept, DRP PLL)                clk_gold = clk_sys/2 (fixed 50 MHz)
 run/target/seed/stop/enc/dec --2FF--> lockstep_tester
                                         LFSR -> {encdec,Kin,Din} --req toggle--> golden_aes (AES_Comp)
                                                                  <--ack toggle-- Dout_golden
                                         tc_dout_exp = Dout_golden
                                         asic_test_controller --scan in / Krdy / Drdy / scan out--> chip
                                         compare chip Dout vs golden --> counters --stable_sync--> VIO
```

* The golden model is clocked from `clk_sys / 2` (toggle FF -> BUFG, constrained as a generated
  clock). It does not follow the chip clock, so sweeping the chip frequency never touches it.
  AES_Comp did not close timing at 100 MHz on this part (-0.5 ns), so it runs at 50 MHz.
  Only the final `Dout` is compared, so the golden speed does not matter.
* Per vector: LFSR step, latch `{EncDec, Kin, Din}`, request the golden result (toggle
  handshake, 2-FF synchronised in both directions), start the chip run, wait for `tc_done`,
  compare. The chip is reset (`RSTn`) before every vector by `asic_test_controller`, as in Lab 2,
  so one failure cannot leak into the next vector.
* Result classes per vector: **match**, **mismatch** (Dout differs; wrong bits counted via
  `last_bad_xor` and a serial popcount), **timeout** (no Kvld/Dvld within `TIMEOUT` cycles, which
  `asic_test_controller` reports as `error`). Error rate = (mismatch + timeout) / vectors.
* `stop_on_err` freezes on the first failing vector so the ILA can be armed on it.
  `last_bad_xor` is the exact `chip ^ golden` pattern.
* Reset: the golden wrapper and the lockstep logic share `core_arst_n`, so a PLL
  reconfiguration clears the counters and both toggle handshakes together. **Read the counters
  before changing frequency**; `lockstep_sweep.tcl` does.

## LFSR configuration and seeds

* 9 xorshift32 lanes (Marsaglia xorshift = a linear-feedback shift register). Each lane has
  period 2^32 - 1. The (a,b,c) shift triples were checked offline by computing the order of the
  32x32 GF(2) transition matrix: M^(2^32-1) = I and M^((2^32-1)/p) != I for p in {3, 5, 17,
  257, 65537}, so each is full period.
* Lane triples (a,b,c): (13,17,5) (5,17,13) (13,17,15) (1,3,10) (1,5,16) (2,5,15) (3,13,7)
  (7,1,9) (11,7,12). Lanes 0-3 form Kin, 4-7 form Din, lane 8 bit 16 is EncDec.
  One LFSR step per vector, so both encrypt and decrypt are exercised about 50/50.
* Seed: VIO `vio_lk_seed` (32 bit); 0 means the default `32'hA5A51234`. Lane seed =
  `seed ^ SOFF[lane]` (distinct odd constants, forced nonzero). The same seed always gives the
  same vector stream, so runs at different voltages and frequencies apply identical vectors.
  Vectors per point = `vio_lk_target` (0 = free-run until `run` drops).

## How to run on the bench (with the chip)

1. Build with `EMU_CHIP=0` (default), program, load `top.ltx`.
2. Bring the board up per the Lab 3 procedure; set VDDRING = VDD_Qn.
3. Console: `source scripts/lockstep_sweep.tcl`, then for each voltage
   `lockstep_sweep Q1 1.00 {150 175 200 225 250} 2000 q1_1v00.csv`
   Use finer steps around the shmoo edge and at least 3 voltages per working quadrant.
4. `python3 scripts/plot_lockstep.py errors.png q*.csv`
5. ILA mismatch capture: set `vio_lk_stop` = 1, trigger ILA probe3 bit 0 (`mism_pulse`) on a
   rising edge, then run. probe3 carries the lockstep debug bus while the tester is active.
6. If the 50 MHz wire ceiling (Lab 3 A.5) limits you, the handshake rewrite is a separate change in
   `asic_test_controller`; this bonus does not change that path.

## Checking without the PCB: `EMU_CHIP=1`

`EMU_CHIP=1` puts `emulated_asic` inside the FPGA in place of the chip, plus a VIO bit
`vio_inj_en` that flips one scan-out bit per vector. This exercises everything above on real
FPGA fabric. Results are in the notes. Build for it:
`vivado -mode batch -source scripts/build.tcl -tclargs $PWD <build_dir> 1`.

## Vivado version

The repo's `.xci` files were written by Vivado 2026.1, which 2023.2 cannot read. `build.tcl`
detects an older Vivado and rebuilds the Lab 2 IPs from `create_ips_2023.tcl` (same parameters).
Under 2026.1 it uses the `.xci` files, including the new `vio_lockstep`.

## Results from the FPGA-only check (emulated chip)

Done on the Basys 3 with `EMU_CHIP=1`; this shows the machinery works, **not** chip behaviour.
`results/emu_chip_sweep_1v00.csv`, `results/emu_chip_error_rate.png`,
`results/ila_mismatch_emu.png` (+ raw `ila_mismatch_emu.csv`).

* 2000 vectors per frequency, default seed. 0 errors from 25 to 185 MHz; error rate 5e-4 at
  190 MHz, 3.6e-2 at 195, 0.39 at 200, 0.89 at 205, 1.0 at 250. That is the AES_Comp critical
  path in fabric failing, a smooth edge of the kind the chip sweep should show.
* Fault injection (1 flipped scan-out bit per vector): 200/200 caught, 200 wrong bits counted,
  `last_bad_xor` = the injected bit.
* Bugs found only on hardware: the golden ack toggle was read without a synchroniser, which gave
  stale expected values (mismatches with zero wrong bits at 125 MHz) and a stall at 150 MHz. Fixed
  with a 2-FF sync plus a consumed-value register; re-run clean to 185 MHz.
* Timing: the design still has setup violations at the 275 MHz default of `clk_wiz_drp`
  (WNS about -0.7 ns, worst paths are in the Lab 2 `asic_test_controller` and autotest as well as
  the lockstep sequencer), so the usable core clock is below that. Golden clock closes with
  5 ns slack.
