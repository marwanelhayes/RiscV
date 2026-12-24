// Used by soc_env_pkg.
package soc_predictor_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import soc_item_pkg::*;
    import clint_item_pkg::*;
    import plic_item_pkg::*;
    import uart_item_pkg::*;

    `uvm_analysis_imp_decl(_clint)
    `uvm_analysis_imp_decl(_plic)
    `uvm_analysis_imp_decl(_uart)

    // Used by soc_env: turns the outputs of the three device models into the events expected at the core, the PLIC and the pins.
    class soc_predictor extends base_predictor #(soc_item);

        `uvm_component_utils(soc_predictor)

        // Constructs the predictor component.
        function new (string name = "soc_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        uvm_analysis_imp_clint #(clint_item, soc_predictor) clint_imp;
        uvm_analysis_imp_plic  #(plic_item, soc_predictor)  plic_imp;
        uvm_analysis_imp_uart  #(uart_item, soc_predictor)  uart_imp;

        bit levels [soc_event_t];

        // Creates one input for each device model.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            clint_imp = new("clint_imp", this);
            plic_imp = new("plic_imp", this);
            uart_imp = new("uart_imp", this);
        endfunction:build_phase

        // Sends one expected event.
        function void expect_event (soc_event_t kind, logic [31:0] value);
            soc_item e = soc_item::type_id::create("e");
            e.Event = kind;
            e.Value = value;
            e.Stamp = $realtime;
            exp_port.write(e);
        endfunction:expect_event

        // Sends an expected event when the level of an interrupt line changes.
        function void level (soc_event_t kind, bit value);
            if(value != (levels.exists(kind) && levels[kind]))
                expect_event(kind, 32'(value));
            levels[kind] = value;
        endfunction:level

        // Forgets every level at reset; all other events of the chip are results, not inputs.
        virtual function void write (soc_item t);
            if(t.Event == EV_RESET)
                levels.delete();
        endfunction:write

        // Expects the timer and software interrupt levels of the CLINT model at the core.
        virtual function void write_clint (clint_item t);
            level(EV_SOFT, t.MSoftIrq);
            level(EV_TIMER, t.MTimerIrq);
        endfunction:write_clint

        // Expects the external interrupt levels of the PLIC model at the core.
        virtual function void write_plic (plic_item t);
            level(EV_MEXT, t.MExtIrq);
            level(EV_SEXT, t.SExtIrq);
        endfunction:write_plic

        // Expects the interrupt level of the UART model at its PLIC source and its bytes at the transmit pins.
        virtual function void write_uart (uart_item t);
            level(EV_UART, t.Irq === 1'b1);
            if(t.TxValid === 1'b1)
                expect_event(EV_TX, 32'(t.TxByte));
        endfunction:write_uart

    endclass:soc_predictor

endpackage:soc_predictor_pkg
