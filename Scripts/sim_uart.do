# =============================================================================
# sim_uart.do
# -----------------------------------------------------------------------------
# Compile, run and inspect the UART unit environment.
# =============================================================================
quit -sim
set ROOT [file normalize [file join [file dirname [file normalize [status file]]] ..]]
do [file join $ROOT Scripts compile.do]
vsim -64 -voptargs=+acc uart_top +cover +UVM_VERBOSITY=UVM_MEDIUM +UVM_MAX_QUIT_COUNT=100

add wave sim:/uart_top/clk
add wave -divider {APB}
foreach signal {rst PSel PEnable PWrite PAddr PWData PStrb PRData} {
    add wave sim:/uart_top/DUT/$signal
}
add wave -divider {Console}
foreach signal {TxByte TxValid RxByte RxValid Irq} {
    add wave sim:/uart_top/DUT/$signal
}
add wave -divider {State}
foreach signal {Ier Lcr FifoEn ThrePending RxCount RdPtr WrPtr} {
    add wave sim:/uart_top/DUT/$signal
}

onfinish stop
run -all
coverage save uart.ucdb
coverage report -detail -output uart_cov.txt
coverage report -summary
