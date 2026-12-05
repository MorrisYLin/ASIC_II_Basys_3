Prebuilt with Vivado 2023.2 for the Basys 3 (XC7A35T), from commit 91504cd sources.

- `top_chip.bit/.ltx`: real chip on the PMOD pins (`EMU_CHIP=0`). Use this one on the bench.
- `top_emulated_chip.bit/.ltx`: chip emulated inside the FPGA (`EMU_CHIP=1`), for checking the lockstep logic without the PCB.

Load the `.ltx` with the bitstream in Hardware Manager so the VIO/ILA probes show up, then see `BONUS_LOCKSTEP.md`.
Build timing is not fully met at the 275 MHz default core clock; set the DRP clock lower (start at 10-50 MHz).
