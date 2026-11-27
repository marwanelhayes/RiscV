# =============================================================================
# sim_pmp.do
# -----------------------------------------------------------------------------
# Compile, run and inspect the PMP unit environment.
# =============================================================================
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]
vsim -64 -voptargs=+acc pmp_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

add wave sim:/pmp_top/clk
add wave -divider {Access}
foreach signal {PAddr Double IsFetch IsStore Mode} {
    add wave sim:/pmp_top/DUT/$signal
}
add wave -divider {Protection}
foreach signal {PmpCfg PmpAddr Allow} {
    add wave sim:/pmp_top/DUT/$signal
}
add wave sim:/pmp_top/intf/Winner
add wave sim:/pmp_top/intf/Partial

onfinish stop
run -all
coverage save pmp.ucdb
coverage report -detail -output pmp_cov.txt
coverage report -summary
