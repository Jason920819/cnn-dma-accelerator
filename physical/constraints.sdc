create_clock -name core_clock -period 10 [get_ports clk]
set data_inputs [all_inputs -no_clocks]
set_input_delay -clock core_clock 1.0 $data_inputs
set_output_delay -clock core_clock 1.0 [all_outputs]
set_clock_uncertainty 0.2 [get_clocks core_clock]
