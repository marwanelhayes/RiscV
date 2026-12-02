# =============================================================================
# sim_plic.do
# -----------------------------------------------------------------------------
# Compile, run and inspect the PLIC unit environment.
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_plic.do
# =============================================================================
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]
vsim -64 -voptargs=+acc plic_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

add wave sim:/plic_top/clk
add wave -divider {APB}
foreach signal {rst PSel PEnable PWrite PAddr PWData PStrb PRData PReady PSlvErr} {
    add wave sim:/plic_top/DUT/$signal
}
add wave -divider {Interrupts}
foreach signal {IrqSources MExtIrq SExtIrq} {
    add wave sim:/plic_top/DUT/$signal
}
add wave -divider {State}
foreach signal {Pending InFlight Enable Threshold Prio} {
    add wave sim:/plic_top/DUT/$signal
}

onfinish stop
run -all
coverage save plic.ucdb
coverage report -detail -output plic_cov.txt
coverage report -summary
