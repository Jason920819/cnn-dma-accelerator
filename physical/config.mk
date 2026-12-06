export PLATFORM = nangate45
export DESIGN_NAME = conv_engine
export VERILOG_FILES = $(PROJECT_DIR)/rtl/conv_engine.sv
export SDC_FILE = $(PROJECT_DIR)/physical/constraints.sdc
export CORE_UTILIZATION = 35
export PLACE_DENSITY = 0.55
export PRE_CTS_TCL = $(PROJECT_DIR)/physical/repair_budget.tcl
export PRE_GLOBAL_ROUTE_TCL = $(PROJECT_DIR)/physical/repair_budget.tcl
# Reserve 40 ps during hold repair for changes in routed parasitics.
export HOLD_SLACK_MARGIN = 0.04
