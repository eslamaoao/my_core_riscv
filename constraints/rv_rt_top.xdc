# -----------------------------------------------------------------------------
# File   : rv_rt_top.xdc
# Owner  : Eslam Ashraf
# Brief  : Timing goal for the FPGA build: 100 MHz (REQ-PPA-003)
# -----------------------------------------------------------------------------

create_clock -name clk -period 10.000 [get_ports i_clk]
