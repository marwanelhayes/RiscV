# =============================================================================
# sim_bus.do
# -----------------------------------------------------------------------------
# Questa simulation do file for the SoC bus verification (axi_decoder,
# boot_rom, axi_apb_bridge behind an AXI master)
# Usage (from the directory that holds the work library, e.g. <repo>/Scratch):
#   do <repo>/Scripts/sim_bus.do
# =============================================================================

quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]

vsim -64 -voptargs=+acc bus_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100


# Add signals to wave
echo "Adding signals to waveform..."

add wave -noupdate -divider {Clock and Reset}
add wave sim:/bus_top/clk
add wave sim:/bus_top/DUT/rst

add wave -noupdate -divider {AXI slave port of the decoder}
add wave sim:/bus_top/DUT/MARAddr
add wave sim:/bus_top/DUT/MARLen
add wave sim:/bus_top/DUT/MARValid
add wave sim:/bus_top/DUT/MARReady
add wave sim:/bus_top/DUT/MRRData
add wave sim:/bus_top/DUT/MRRResp
add wave sim:/bus_top/DUT/MRRLast
add wave sim:/bus_top/DUT/MRRValid
add wave sim:/bus_top/DUT/MAWAddr
add wave sim:/bus_top/DUT/MAWLen
add wave sim:/bus_top/DUT/MAWValid
add wave sim:/bus_top/DUT/MAWReady
add wave sim:/bus_top/DUT/MWData
add wave sim:/bus_top/DUT/MWStrb
add wave sim:/bus_top/DUT/MWValid
add wave sim:/bus_top/DUT/MWReady
add wave sim:/bus_top/DUT/MBResp
add wave sim:/bus_top/DUT/MBValid

add wave -noupdate -divider {Decoder state}
add wave sim:/bus_top/DUT/RdBusy
add wave sim:/bus_top/DUT/RdTgt
add wave sim:/bus_top/DUT/WrBusy
add wave sim:/bus_top/DUT/WrTgt
add wave sim:/bus_top/DUT/ErrWDone

add wave -noupdate -divider {AXI to APB bridge}
add wave sim:/bus_top/Bridge/State
add wave sim:/bus_top/Bridge/Dev
add wave sim:/bus_top/Bridge/Half
add wave sim:/bus_top/PSelFinisher
add wave sim:/bus_top/PSelClint
add wave sim:/bus_top/PSelPlic
add wave sim:/bus_top/PSelUart
add wave sim:/bus_top/PEnable
add wave sim:/bus_top/PWrite
add wave sim:/bus_top/PAddr
add wave sim:/bus_top/PWData
add wave sim:/bus_top/PStrb

# Run simulation
onfinish stop
run -all

# Save and report functional coverage
coverage save bus.ucdb
coverage report -detail -output bus_cov.txt
coverage report -summary

echo "Simulation complete!"
