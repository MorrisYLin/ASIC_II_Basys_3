# Creates the vio_lockstep IP used by the golden-model lockstep bonus.
# Run once from the repo root:  vivado -mode batch -source scripts/create_vio_lockstep.tcl
# (or paste the create_ip block into the Tcl console of your open project)
create_project -in_memory -part xc7a35tcpg236-1 tmp_vio
create_ip -name vio -vendor xilinx.com -library ip -version 3.0 -module_name vio_lockstep \
  -dir [file normalize sources_1/ip]
set_property -dict [list \
  CONFIG.C_NUM_PROBE_IN  {12} \
  CONFIG.C_NUM_PROBE_OUT {7}  \
  CONFIG.C_PROBE_IN0_WIDTH  {1}   CONFIG.C_PROBE_IN1_WIDTH  {1}   CONFIG.C_PROBE_IN2_WIDTH  {1} \
  CONFIG.C_PROBE_IN3_WIDTH  {32}  CONFIG.C_PROBE_IN4_WIDTH  {32}  CONFIG.C_PROBE_IN5_WIDTH  {32} \
  CONFIG.C_PROBE_IN6_WIDTH  {32}  CONFIG.C_PROBE_IN7_WIDTH  {32}  CONFIG.C_PROBE_IN8_WIDTH  {32} \
  CONFIG.C_PROBE_IN9_WIDTH  {128} CONFIG.C_PROBE_IN10_WIDTH {4}   CONFIG.C_PROBE_IN11_WIDTH {1} \
  CONFIG.C_PROBE_OUT0_WIDTH {1}   CONFIG.C_PROBE_OUT1_WIDTH {32}  CONFIG.C_PROBE_OUT2_WIDTH {32} \
  CONFIG.C_PROBE_OUT3_WIDTH {1}   CONFIG.C_PROBE_OUT4_WIDTH {1}   CONFIG.C_PROBE_OUT5_WIDTH {1} CONFIG.C_PROBE_OUT6_WIDTH {1} \
  CONFIG.C_PROBE_OUT0_INIT_VAL {0x0} CONFIG.C_PROBE_OUT1_INIT_VAL {0x00000400} \
  CONFIG.C_PROBE_OUT2_INIT_VAL {0x00000000} \
] [get_ips vio_lockstep]
generate_target all [get_ips vio_lockstep]
close_project
