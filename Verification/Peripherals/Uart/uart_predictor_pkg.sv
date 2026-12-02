// =============================================================================
// uart_predictor_pkg.sv
// -----------------------------------------------------------------------------
// UART reference model, written from card B7 (W3c) and UART_16550.md, never from
// the RTL. One expected item per monitored clock; outputs are those the DUT
// shows in this cycle (registers as they stand before the clock edge), then the
// model state takes the edge ("emit before update").
//
// Models:
//   - APB4 access = PSel && PEnable; offsets >= 8 read 0, writes ignored
//   - byte register n in lane n%4 of word n/4 (PAddr[2]); a write stores every
//     strobed lane (DLAB as it stood before the access); a read returns the
//     whole word, its side effect belongs to register PAddr[2:0] only
//   - RBR/THR, IER (4 bits), IIR/FCR (FIFO-enable bit), LCR (DLAB), MCR, LSR =
//     {0,TEMT=1,THRE=1,0000,DR}, MSR = 0xB0, SCR, DLL/DLM behind DLAB
//   - RX FIFO of UART_RX_DEPTH; a byte arriving with the FIFO full is dropped
//     (full is judged before this cycle's pop); RBR read pops (DLAB = 0)
//   - TxValid / TxByte one cycle after a THR write (DLAB = 0)
//   - ThrePending: set by a THR write and by IER.ETBEI 0 -> 1, cleared by an
//     IIR read that reports THRE; IIR priority RX 0x04 > THRE 0x02 > none 0x01,
//     bits 7:6 = 11 when FCR enabled the FIFO
//   - Irq = (ERBFI & DR) | (ETBEI & ThrePending)
//   - reset (rst low) clears all of it
// Model flags on the expected item (ThrWrote, RxTaken, RbrPopped) feed the
// scoreboard byte-stream check.
// =============================================================================
package uart_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import uart_item_pkg::*;

    class uart_predictor extends base_predictor #(uart_item);

        `uvm_component_utils(uart_predictor)

        function new (string name = "uart_predictor", uvm_component parent = null);
            super.new(name, parent);
            reset_state();
        endfunction:new

        bit [3:0] ier;
        bit       fifo_en;
        bit [7:0] lcr, mcr, scr, dll, dlm;
        bit       thre_pend;
        bit [7:0] rx_q[$];
        bit       tx_valid;
        bit [7:0] tx_byte;

        function void reset_state ();
            ier = '0;
            fifo_en = 1'b0;
            lcr = '0;
            mcr = '0;
            scr = '0;
            dll = '0;
            dlm = '0;
            thre_pend = 1'b0;
            rx_q.delete();
            tx_valid = 1'b0;
            tx_byte = '0;
        endfunction:reset_state

        function bit rx_int ();
            return ier[0] && (rx_q.size() != 0);
        endfunction:rx_int

        function bit thre_int ();
            return ier[1] && thre_pend;
        endfunction:thre_int

        function bit [7:0] iir ();
            bit [3:0] id;
            id = rx_int() ? 4'h4 : (thre_int() ? 4'h2 : 4'h1);
            return {fifo_en, fifo_en, 2'b00, id};
        endfunction:iir

        function bit [7:0] read_reg (int n);
            case (n)
                0: return lcr[7] ? dll : (rx_q.size() != 0 ? rx_q[0] : 8'h00);
                1: return lcr[7] ? dlm : {4'h0, ier};
                2: return iir();
                3: return lcr;
                4: return mcr;
                5: return {1'b0, 1'b1, 1'b1, 4'b0000, 1'(rx_q.size() != 0)};   // {0, TEMT, THRE, 0000, DR}
                6: return 8'hB0;
                default: return scr;
            endcase
        endfunction:read_reg

        // dlab: DLAB as it stood before the access
        function void write_reg (int n, bit [7:0] b, bit dlab, uart_item e);
            case (n)
                0: if (dlab)
                   begin
                       dll = b;
                   end
                   else
                   begin
                       tx_valid = 1'b1;
                       tx_byte = b;
                       thre_pend = 1'b1;
                       e.ThrWrote = 1'b1;
                   end
                1: if (dlab)
                   begin
                       dlm = b;
                   end
                   else
                   begin
                       if(b[1] && !ier[1])
                           thre_pend = 1'b1;
                       ier = b[3:0];
                   end
                2: fifo_en = b[0];
                3: lcr = b;
                4: mcr = b;
                7: scr = b;
                default: ;      // LSR, MSR: read only
            endcase
        endfunction:write_reg

        // Register-model backdoor write (uvm_hdl_deposit into the DUT register): the
        // model follows it, no side effect (a deposit is not an APB access)
        function void poke (string name, bit [7:0] b);
            case (name)
                "THR": tx_byte = b;
                "IER": ier = b[3:0];
                "LCR": lcr = b;
                "MCR": mcr = b;
                "SCR": scr = b;
                "DLL": dll = b;
                "DLM": dlm = b;
                default: ;
            endcase
        endfunction:poke

        virtual function void write (uart_item t);
            uart_item e;
            bit access, inwin, dlab, rx_ok;
            int word, n;

            e = uart_item::type_id::create("exp");
            e.copy_inputs(t);
            e.PReady = 1'b1;
            e.PSlvErr = 1'b0;
            if(!t.rst)
            begin
                reset_state();
                exp_port.write(e);
                return;
            end

            access = t.PSel && t.PEnable;
            inwin = (t.PAddr[7:3] == '0);
            word = t.PAddr[2];
            dlab = lcr[7];

            // Outputs of this cycle
            e.Irq = rx_int() || thre_int();
            e.TxValid = tx_valid;
            e.TxByte = tx_byte;
            e.PRData = '0;
            if(inwin)
            begin
                for(int lane = 0; lane < 4; lane++)
                    e.PRData[8*lane +: 8] = read_reg(4*word + lane);
            end

            // Edge: RX full check uses the count before this cycle's pop
            rx_ok = t.RxValid && (rx_q.size() < UART_RX_DEPTH);
            tx_valid = 1'b0;
            if(access && inwin && t.PWrite)
            begin
                for(int lane = 0; lane < 4; lane++)
                begin
                    if(t.PStrb[lane])
                        write_reg(4*word + lane, t.PWData[8*lane +: 8], dlab, e);
                end
            end
            if(access && inwin && !t.PWrite)
            begin
                n = t.PAddr[2:0];
                if(n == 0 && !dlab && rx_q.size() != 0)
                begin
                    void'(rx_q.pop_front());
                    e.RbrPopped = 1'b1;
                end
                if(n == 2 && !rx_int() && thre_int())
                    thre_pend = 1'b0;
            end
            if(rx_ok)
            begin
                rx_q.push_back(t.RxByte);
                e.RxTaken = 1'b1;
            end
            exp_port.write(e);
        endfunction:write

    endclass:uart_predictor

endpackage:uart_predictor_pkg
