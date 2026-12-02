# =============================================================================
# sim_clint.do
# -----------------------------------------------------------------------------
# Questa simulation do file for CLINT verification
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_clint.do
# =============================================================================

quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]

vsim -64 -voptargs=+acc clint_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100


# Add signals to wave
echo "Adding signals to waveform..."

add wave -noupdate -divider {Clock and Reset}
add wave sim:/clint_top/clk
add wave sim:/clint_top/DUT/rst

add wave -noupdate -divider {APB Port}
add wave sim:/clint_top/DUT/PSel
add wave sim:/clint_top/DUT/PEnable
add wave sim:/clint_top/DUT/PWrite
add wave sim:/clint_top/DUT/PAddr
add wave sim:/clint_top/DUT/PWData
add wave sim:/clint_top/DUT/PStrb
add wave sim:/clint_top/DUT/PRData

add wave -noupdate -divider {Registers and Outputs}
add wave sim:/clint_top/DUT/MsipBit
add wave sim:/clint_top/DUT/TimeCmp
add wave sim:/clint_top/DUT/TimeCnt
add wave sim:/clint_top/DUT/DivCnt
add wave sim:/clint_top/DUT/MTimerIrq
add wave sim:/clint_top/DUT/MSoftIrq

# Run simulation
onfinish stop
run -all

# Save and report functional coverage
coverage save clint.ucdb
coverage report -detail -output clint_cov.txt
coverage report -summary

echo "Simulation complete!"
