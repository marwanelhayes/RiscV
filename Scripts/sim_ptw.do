# =============================================================================
# sim_ptw.do
# -----------------------------------------------------------------------------
# Questa simulation do file for PTW verification
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_ptw.do
# =============================================================================

# Compile design and verification (if not already compiled)
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]

# Load simulation
vsim -64 -voptargs=+acc ptw_top +cover +UVM_VERBOSITY=UVM_HIGH +UVM_MAX_QUIT_COUNT=100

# Add signals to wave
echo "Adding signals to waveform..."

# Main clock and reset
add wave -noupdate -divider {Clock and Reset}
add wave sim:/ptw_top/clk
add wave -r sim:/ptw_top/DUT/*
