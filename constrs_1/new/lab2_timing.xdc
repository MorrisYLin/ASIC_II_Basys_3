# Lab 2 timing constraints (implementation only)

set clk_sys_c  [get_clocks -of_objects [get_nets clk_sys]]
set clk_ila_c  [get_clocks -of_objects [get_nets clk_ila]]
set clk_core_c [get_clocks -of_objects [get_nets clk_core]]

# s_clk = clk_core / 16 (SCAN_DIV = 8)
create_generated_clock -name s_clk -source [get_pins u_tc/s_clk_reg/C] -divide_by 16 \
  [get_pins u_tc/s_clk_reg/Q]

# Bonus: golden-model clock = clk_sys / 2 (toggle FF -> BUFG)
create_generated_clock -name clk_gold -source [get_pins gold_tgl_reg/C] \
  -divide_by 2 [get_pins gold_tgl_reg/Q]

# clock domains are unrelated
set_clock_groups -asynchronous \
  -group $clk_sys_c \
  -group $clk_ila_c \
  -group [get_clocks -include_generated_clocks $clk_core_c] \
  -group [get_clocks clk_gold]

set_false_path -from [get_ports btnC]
set_false_path -to [get_ports {led[*]}]

# Lab 3: chip pins on PMOD
# create_generated_clock -name chip_clk -source [get_pins u_clk_drp/clk_out1] \
#   -multiply_by 1 [get_ports chip_CLK]
# set_output_delay -clock chip_clk -max  2.0 [get_ports {chip_Krdy chip_Drdy chip_RSTn}]
# set_output_delay -clock chip_clk -min -1.0 [get_ports {chip_Krdy chip_Drdy chip_RSTn}]
# set_input_delay  -clock chip_clk -max  8.0 [get_ports {chip_BSY chip_Kvld chip_Dvld chip_s_out}]
# set_input_delay  -clock chip_clk -min  1.0 [get_ports {chip_BSY chip_Kvld chip_Dvld chip_s_out}]
