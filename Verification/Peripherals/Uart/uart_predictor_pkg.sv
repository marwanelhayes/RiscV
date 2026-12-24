// Used by uart_env_pkg and uart_ral_pkg.
package uart_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import uart_item_pkg::*;

    // Used by uart_env_pkg as the predictor parameter of uart_env.
    class uart_predictor extends base_predictor #(uart_item);

        `uvm_component_utils(uart_predictor)

        // Creates the predictor with its UVM name and parent.
        function new (string name = "uart_predictor", uvm_component parent = null);
            super.new(name, parent);
            reset_state();
        endfunction:new

        bit [3:0] ier;
        bit       fifo_en;
        bit [7:0] lcr, mcr, scr, dll, dlm;
        bit [3:0] msr_last;
        bit [3:0] msr_delta;
        bit       thre_pend;
        bit [7:0] rx_q[$];
        bit       oe;
        bit       tx_valid;
        bit [7:0] tx_byte;

        // Resets the predicted registers to their power-on state.
        function void reset_state ();
            ier = '0;
            fifo_en = 1'b0;
            lcr = '0;
            mcr = '0;
            msr_last = 4'hB;
            msr_delta = '0;
            scr = '0;
            dll = '0;
            dlm = '0;
            thre_pend = 1'b0;
            rx_q.delete();
            oe = 1'b0;
            tx_valid = 1'b0;
            tx_byte = '0;
        endfunction:reset_state

        // Returns 1 when the line-status interrupt is enabled and an overrun is flagged.
        function bit rls_int ();
            return ier[2] && oe;
        endfunction:rls_int

        // Returns 1 when the received-data interrupt is enabled and data is pending.
        function bit rx_int ();
            return ier[0] && (rx_q.size() != 0);
        endfunction:rx_int

        // Returns 1 when the transmit-empty interrupt is enabled and pending.
        function bit thre_int ();
            return ier[1] && thre_pend;
        endfunction:thre_int

        // Returns the modem status lines: the four modem outputs looped back in loopback, otherwise CTS, DSR and DCD asserted.
        function bit [3:0] msr_lines ();
            return mcr[4] ? {mcr[3], mcr[2], mcr[0], mcr[1]} : 4'hB;
        endfunction:msr_lines

        // Returns 1 when the modem status interrupt is enabled and a change bit is set.
        function bit ms_int ();
            return ier[3] && (msr_delta != '0);
        endfunction:ms_int

        // Returns the predicted interrupt identification register value.
        function bit [7:0] iir ();
            bit [3:0] id;
            id = rls_int() ? 4'h6 : (rx_int() ? 4'h4 : (thre_int() ? 4'h2 : (ms_int() ? 4'h0 : 4'h1)));
            return {fifo_en, fifo_en, 2'b00, id};
        endfunction:iir

        // Returns the predicted read value of the register at the given index.
        function bit [7:0] read_reg (int n);
            // Selects the predicted value of the addressed register.
            case (n)
                0: return lcr[7] ? dll : (rx_q.size() != 0 ? rx_q[0] : 8'h00);
                1: return lcr[7] ? dlm : {4'h0, ier};
                2: return iir();
                3: return lcr;
                4: return mcr;
                5: return {1'b0, 1'b1, 1'b1, 3'b000, oe, 1'(rx_q.size() != 0)};
                6: return {msr_lines(), msr_delta};
                default: return scr;
            endcase
        endfunction:read_reg

        // Applies a write to the register at the given index, using the DLAB state before the access.
        function void write_reg (int n, bit [7:0] b, bit dlab, uart_item e);
            // Applies a write to the register at the given index.
            case (n)
                0: if (dlab)
                   begin
                       dll = b;
                   end
                   else
                   begin
                       thre_pend = 1'b1;
                       if(!mcr[4])
                       begin
                           tx_valid = 1'b1;
                           tx_byte = b;
                           e.ThrWrote = 1'b1;
                       end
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
                4: mcr = {2'b00, b[5:0]};
                7: scr = b;
                default: ;
            endcase
        endfunction:write_reg

        // Sets the predicted state of the named register from a register-model backdoor write.
        function void poke (string name, bit [7:0] b);
            // Sets the predicted state of the named register from a backdoor write.
            case (name)
                "THR": tx_byte = b;
                "IER": ier = b[3:0];
                "LCR": lcr = b;
                "MCR": mcr = {2'b00, b[5:0]};
                "SCR": scr = b;
                "DLL": dll = b;
                "DLM": dlm = b;
                default: ;
            endcase
        endfunction:poke

        // Updates the predicted register state and queues from each UART item.
        virtual function void write (uart_item t);
            uart_item e;
            bit access, inwin, dlab, write, loop, fifo_was, clear, in_valid;
            bit [7:0] in_byte;
            bit [3:0] lines;
            int word, n, limit;

            e = uart_item::type_id::create("e");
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

            e.Irq = rls_int() || rx_int() || thre_int() || ms_int();
            e.TxValid = tx_valid;
            e.TxByte = tx_byte;
            e.PRData = '0;
            if(inwin)
            begin
                for(int lane = 0; lane < 4; lane++)
                    e.PRData[8*lane +: 8] = read_reg(4*word + lane);
            end

            write = access && inwin && t.PWrite;
            loop = mcr[4];
            fifo_was = fifo_en;
            limit = fifo_en ? UART_RX_DEPTH : 1;
            clear = write && word == 0 && t.PStrb[2] && (t.PWData[16] != fifo_en || (t.PWData[16] && t.PWData[17]));
            in_valid = loop ? (write && word == 0 && t.PStrb[0] && !dlab) : t.RxValid;
            in_byte = loop ? t.PWData[7:0] : t.RxByte;
            lines = msr_lines();
            tx_valid = 1'b0;
            if(write)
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
                if(n == 2 && !rls_int() && !rx_int() && thre_int())
                    thre_pend = 1'b0;
                if(n == 5)
                    oe = 1'b0;
            end
            if(access && inwin && !t.PWrite && t.PAddr[2:0] == 3'd6)
                msr_delta = '0;
            msr_delta |= {lines[3] ^ msr_last[3], msr_last[2] & ~lines[2], lines[1] ^ msr_last[1], lines[0] ^ msr_last[0]};
            msr_last = lines;
            if(clear)
            begin
                rx_q.delete();
                e.RxCleared = 1'b1;
            end
            if(in_valid)
            begin
                e.RxLoop = loop;
                if(rx_q.size() < limit)
                begin
                    rx_q.push_back(in_byte);
                    e.RxTaken = 1'b1;
                end
                else
                begin
                    oe = 1'b1;
                    if(!fifo_was)
                    begin
                        rx_q[0] = in_byte;
                        e.RxReplaced = 1'b1;
                    end
                end
            end
            exp_port.write(e);
        endfunction:write

    endclass:uart_predictor

endpackage:uart_predictor_pkg
