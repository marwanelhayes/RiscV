// =============================================================================
// uart_scoreboard_pkg.sv
// -----------------------------------------------------------------------------
// UART scoreboard: in-order cycle compare (tb_base_pkg::base_scoreboard) plus the
// byte-stream check of the card:
//   TX: every accepted THR byte appears once on TxByte/TxValid, in order.
//   RX: every injected RX byte that the FIFO took is read once from RBR, in order.
// The queues take the accept / pop decisions from the model flags of the expected
// item and the bytes themselves from the actual pins (RxByte of the input, PRData
// of the RBR read), so a DUT that loses, repeats or reorders a byte is caught
// even if the model FIFO agreed. A reset empties both queues.
// =============================================================================
package uart_scoreboard_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import uart_item_pkg::*;

    // =========================================================================
    // uart_scoreboard: cycle compare and byte-stream check
    // =========================================================================
    class uart_scoreboard extends base_scoreboard #(uart_item);

        `uvm_component_utils(uart_scoreboard)

        function new (string name = "uart_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        bit [7:0] tx_q     [$];
        bit [7:0] rx_q     [$];
        int       tx_bytes;
        int       rx_bytes;

        virtual function void check_one (uart_item act, uart_item exp);
            super.check_one(act, exp);
            if(!act.rst)
            begin
                tx_q.delete();
                rx_q.delete();
                return;
            end
            // TxValid of this cycle belongs to a write of an earlier cycle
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
            // RBR read pops before this cycle's byte arrives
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
            if(exp.RxTaken)
                rx_q.push_back(act.RxByte);
        endfunction:check_one

        // The test drains the FIFO and idles at the end: nothing may be left
        virtual function void check_phase (uvm_phase phase);
            super.check_phase(phase);
            if(tx_q.size() != 0)
                `uvm_error(get_type_name(), $sformatf("%0d THR bytes never reached TxByte", tx_q.size()))
            if(rx_q.size() != 0)
                `uvm_error(get_type_name(), $sformatf("%0d injected RX bytes were never read from RBR", rx_q.size()))
        endfunction:check_phase

        virtual function void report_phase (uvm_phase phase);
            super.report_phase(phase);
            `uvm_info(get_type_name(), $sformatf("TX bytes checked = %0d, RX bytes checked = %0d", tx_bytes, rx_bytes), UVM_MEDIUM)
        endfunction:report_phase

    endclass:uart_scoreboard

endpackage:uart_scoreboard_pkg
