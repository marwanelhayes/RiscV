# =============================================================================
# sim_rvc.do
# -----------------------------------------------------------------------------
# Compile, run and inspect the RVC unit environment.
# =============================================================================
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]
vsim -64 -voptargs=+acc rvc_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

add wave sim:/rvc_top/Parcel
add wave sim:/rvc_top/Expanded
add wave sim:/rvc_top/Expected

onfinish stop
run -all
coverage save rvc.ucdb
coverage report -detail -output rvc_cov.txt
coverage report -summary
