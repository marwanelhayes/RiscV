# =============================================================================
# sim_tlb.do
# -----------------------------------------------------------------------------
# Questa simulation do file for TLB verification
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_tlb.do
# =============================================================================

# Compile design and verification (if not already compiled)
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]

# Load simulation
vsim -64 -voptargs=+acc tlb_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

# Add signals to wave
echo "Adding signals to waveform..."

# Main clock and reset
add wave -noupdate -divider {Clock and Reset}
add wave sim:/tlb_top/clk
add wave sim:/tlb_top/DUT/rst

# Lookup
add wave -noupdate -divider {Lookup}
add wave sim:/tlb_top/DUT/VAddr
add wave sim:/tlb_top/DUT/IsFetch
add wave sim:/tlb_top/DUT/IsStore
add wave sim:/tlb_top/DUT/Mode
add wave sim:/tlb_top/DUT/Sum
add wave sim:/tlb_top/DUT/Mxr
add wave sim:/tlb_top/DUT/TLBHit
add wave sim:/tlb_top/DUT/PAddr
add wave sim:/tlb_top/DUT/PageFault

# Refill and flush
add wave -noupdate -divider {Refill and Flush}
add wave sim:/tlb_top/DUT/RefillEn
add wave sim:/tlb_top/DUT/RefillVPN
add wave sim:/tlb_top/DUT/RefillPPN
add wave sim:/tlb_top/DUT/RefillMega
add wave sim:/tlb_top/DUT/RefillFlags
add wave sim:/tlb_top/DUT/FlushAll

# Run simulation
onfinish stop
run -all

# Save and report functional coverage
coverage save tlb.ucdb
coverage report -detail -output tlb_cov.txt
coverage report -summary

echo "Simulation complete!"