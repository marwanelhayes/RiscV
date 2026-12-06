# =============================================================================
# sim_fpu.do
# -----------------------------------------------------------------------------
# Questa simulation do file for FPU verification
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_fpu.do
# =============================================================================

# Compile design and verification (if not already compiled)
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]

# Load simulation
# -----------------------------------------------------------------------------
vsim -64 -voptargs=+acc flp_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

# Add signals to wave
echo "Adding signals to waveform..."

# Main clock and reset
add wave -noupdate -divider {Clock and Reset}
add wave sim:/flp_top/clk
add wave sim:/flp_top/DUT/rst

# DUT input signals
add wave -noupdate -divider {DUT Inputs}
add wave sim:/flp_top/DUT/valid
add wave sim:/flp_top/DUT/InA
add wave sim:/flp_top/DUT/InB
add wave sim:/flp_top/DUT/operation
add wave sim:/flp_top/DUT/round_mode
add wave sim:/flp_top/DUT/RdF
add wave sim:/flp_top/DUT/MoveOperation
add wave sim:/flp_top/DUT/RegWrite

# DUT output signals
add wave -noupdate -divider {DUT Outputs}
add wave sim:/flp_top/DUT/Result
add wave sim:/flp_top/DUT/RdFOut
add wave sim:/flp_top/DUT/RegWriteOut
add wave sim:/flp_top/DUT/MoveOperationOut
add wave sim:/flp_top/DUT/busy
add wave sim:/flp_top/DUT/done

# Status flags
add wave -noupdate -divider {Status Flags}
add wave sim:/flp_top/DUT/Overflow
add wave sim:/flp_top/DUT/Underflow
add wave sim:/flp_top/DUT/NaN
add wave sim:/flp_top/DUT/Inf
add wave sim:/flp_top/DUT/Zero
add wave sim:/flp_top/DUT/InvalidDiv

# FPU Internal Signals
add wave -noupdate -divider {FPU signals}
add wave sim:/flp_top/DUT/*

# Clear simulation transcript for clear message reading
catch {.main clear}

# Run simulation
onfinish stop
run -all

# Save and report functional coverage
coverage save fpu.ucdb
coverage report -detail -output fpu_cov.txt
coverage report -summary

echo "Simulation complete!"
