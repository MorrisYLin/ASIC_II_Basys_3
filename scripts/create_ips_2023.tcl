# Recreates the Lab 2 IPs for Vivado versions older than the one that wrote the repo's .xci
# files (the repo was saved by Vivado 2026.1, which 2023.2 cannot read). Same parameters as
# the .xci files. Needs $root (repo root) to be set by the caller.
create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz_fixed
set_property -dict [list CONFIG.PRIM_IN_FREQ {100.000} CONFIG.NUM_OUT_CLKS {3} \
  CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT3_USED {true} \
  CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {100.000} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} \
  CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {100.000} CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
  CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} CONFIG.RESET_TYPE {ACTIVE_HIGH}] [get_ips clk_wiz_fixed]

create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz_drp
set_property -dict [list CONFIG.PRIMITIVE {PLL} CONFIG.USE_DYN_RECONFIG {true} \
  CONFIG.INTERFACE_SELECTION {Enable_DRP} CONFIG.PRIM_IN_FREQ {100.000} \
  CONFIG.PRIM_SOURCE {No_buffer} CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {275} \
  CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true} CONFIG.RESET_TYPE {ACTIVE_HIGH}] [get_ips clk_wiz_drp]

create_ip -name blk_mem_gen -vendor xilinx.com -library ip -module_name blk_mem_gen_0
set_property -dict [list CONFIG.Memory_Type {Single_Port_ROM} CONFIG.Write_Width_A {512} \
  CONFIG.Write_Depth_A {32} CONFIG.Enable_A {Use_ENA_Pin} \
  CONFIG.Register_PortA_Output_of_Memory_Primitives {true} CONFIG.Load_Init_File {true} \
  CONFIG.Coe_File "$root/sources_1/mem/aes_vectors.coe"] [get_ips blk_mem_gen_0]

create_ip -name vio -vendor xilinx.com -library ip -module_name vio_0
set_property -dict [list CONFIG.C_NUM_PROBE_IN {17} CONFIG.C_NUM_PROBE_OUT {12} \
  CONFIG.C_PROBE_IN0_WIDTH {1} CONFIG.C_PROBE_IN1_WIDTH {1} CONFIG.C_PROBE_IN2_WIDTH {1} \
  CONFIG.C_PROBE_IN3_WIDTH {128} CONFIG.C_PROBE_IN4_WIDTH {16} CONFIG.C_PROBE_IN5_WIDTH {4} \
  CONFIG.C_PROBE_IN10_WIDTH {32} CONFIG.C_PROBE_IN14_WIDTH {32} CONFIG.C_PROBE_IN15_WIDTH {6} \
  CONFIG.C_PROBE_IN16_WIDTH {5} \
  CONFIG.C_PROBE_OUT3_WIDTH {128} CONFIG.C_PROBE_OUT4_WIDTH {128} CONFIG.C_PROBE_OUT5_WIDTH {128} \
  CONFIG.C_PROBE_OUT7_WIDTH {7} CONFIG.C_PROBE_OUT8_WIDTH {7} CONFIG.C_PROBE_OUT9_WIDTH {6} \
  CONFIG.C_PROBE_OUT3_INIT_VAL {0x000102030405060708090a0b0c0d0e0f} \
  CONFIG.C_PROBE_OUT4_INIT_VAL {0x00112233445566778899aabbccddeeff} \
  CONFIG.C_PROBE_OUT5_INIT_VAL {0x69c4e0d86a7b0430d8cdb78070b4c55a} \
  CONFIG.C_PROBE_OUT7_INIT_VAL {0x0A} CONFIG.C_PROBE_OUT8_INIT_VAL {0x0A} \
  CONFIG.C_PROBE_OUT9_INIT_VAL {0x01}] [get_ips vio_0]

create_ip -name ila -vendor xilinx.com -library ip -module_name ila_0
set_property -dict [list CONFIG.C_NUM_OF_PROBES {4} CONFIG.C_DATA_DEPTH {8192} \
  CONFIG.C_PROBE0_WIDTH {11} CONFIG.C_PROBE1_WIDTH {8} CONFIG.C_PROBE2_WIDTH {18} \
  CONFIG.C_PROBE3_WIDTH {42} CONFIG.C_EN_STRG_QUAL {0} CONFIG.ALL_PROBE_SAME_MU_CNT {1}] [get_ips ila_0]
