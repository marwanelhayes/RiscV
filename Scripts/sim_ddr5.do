# =============================================================================
# sim_ddr5.do
# -----------------------------------------------------------------------------
# Compile, run and inspect one test of the DDR5 controller bench.
# Usage: set DDR5_TEST <name> (default axi_basic_rw_vseq), set BENCH_MODEL 1
# for the bench model in place of the controller, then do <repo>/Scripts/sim_ddr5.do
# =============================================================================
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
if {![info exists DDR5_TEST]} {set DDR5_TEST axi_basic_rw_vseq}
if {![info exists BENCH_MODEL]} {set BENCH_MODEL 0}
do [file join $ROOT Scripts compile.do]
vsim -64 -voptargs="+acc -timescale 1ns/1ps" ddr5_top -GBENCH_MODEL=$BENCH_MODEL +DDR5_TEST=$DDR5_TEST +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

add wave -divider {AXI}
add wave sim:/ddr5_top/axi_intf/*
add wave -divider {APB}
add wave sim:/ddr5_top/apb_intf/*
add wave -divider {PHY}
add wave sim:/ddr5_top/phy_intf/*

onfinish stop
run -all
coverage save ddr5.ucdb
coverage report -detail -output ddr5_cov.txt
coverage report -summary
