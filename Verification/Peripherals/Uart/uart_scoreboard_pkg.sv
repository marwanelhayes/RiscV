// Used by uart_env_pkg.
package uart_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_env_pkg as the scoreboard parameter of uart_env.
    class uart_scoreboard extends base_scoreboard #(uart_item);

        `uvm_component_utils(uart_scoreboard)

        // Creates the scoreboard with its UVM name and parent.
        function new (string name = "uart_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        bit [7:0] tx_q[$];
        bit [7:0] rx_q[$];
        int       tx_bytes;
        int       rx_bytes;
        bit       drained = 1;

        // Compares each cycle of actual and expected items and checks the TX and RX byte streams.
        virtual function void check_one (uart_item act, uart_item exp);
            super.check_one(act, exp);
            if(!act.rst)
            begin
                tx_q.delete();
                rx_q.delete();
                return;
            end
            if(act.TxValid)
            begin
                if(tx_q.size() == 0)
                begin
                    `uvm_error(get_type_name(), "TxValid without a THR write")
                end
                else if(act.TxByte !== tx_q.pop_front())
                begin
                    `uvm_error(get_type_name(), "TxByte differs from the THR byte")
                end
                else
                begin
                    tx_bytes++;
                end
            end
            if(exp.ThrWrote)
                tx_q.push_back(act.PWData[7:0]);
            if(exp.RbrPopped)
            begin
                if(rx_q.size() == 0)
                begin
                    `uvm_error(get_type_name(), "RBR popped a byte that was never injected")
                end
                else if(act.PRData[7:0] !== rx_q.pop_front())
                begin
                    `uvm_error(get_type_name(), "RBR byte differs from the injected stream")
                end
                else
                begin
                    rx_bytes++;
                end
            end
            if(exp.RxCleared)
                rx_q.delete();
            if(exp.RxReplaced)
                rx_q.delete();
            if(exp.RxTaken || exp.RxReplaced)
                rx_q.push_back(exp.RxLoop ? act.PWData[7:0] : act.RxByte);
        endfunction:check_one

        // Checks that no byte is left at the end of the test; received bytes may stay when the software does not drain the FIFO.
        virtual function void check_phase (uvm_phase phase);
            super.check_phase(phase);
            if(tx_q.size() != 0)
                `uvm_error(get_type_name(), $sformatf("%0d THR bytes never reached TxByte", tx_q.size()))
            if(drained && rx_q.size() != 0)
                `uvm_error(get_type_name(), $sformatf("%0d injected RX bytes were never read from RBR", rx_q.size()))
        endfunction:check_phase

        // Reports the number of TX and RX bytes checked.
        virtual function void report_phase (uvm_phase phase);
            super.report_phase(phase);
            `uvm_info(get_type_name(), $sformatf("TX bytes checked = %0d, RX bytes checked = %0d", tx_bytes, rx_bytes), UVM_MEDIUM)
        endfunction:report_phase

    endclass:uart_scoreboard

endpackage:uart_scoreboard_pkg
