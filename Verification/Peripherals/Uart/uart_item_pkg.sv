// =============================================================================
// uart_item_pkg.sv
// -----------------------------------------------------------------------------
// UART sequence item: one bus cycle as the monitor sees it, or one stimulus
// transaction as the driver plays it.
//
// Driver side: a transfer kind is one APB4 transfer (setup cycle, access
// cycle); RxByte / RxValid are applied in the access cycle. K_RX is one idle
// bus cycle with an RX byte (bursts = consecutive K_RX); K_IDLE is one idle
// cycle. K_RAL is the item the RAL adapter builds (byte view, see the driver
// lane steering in uart_interface). Monitor side: one item per clock.
//
// Stimulus kinds follow the register map of the card: byte registers sit in
// byte lane n%4, so every single-register write strobes exactly its lane.
// K_WORD (whole word, any strobes) and K_OUT (offsets >= 8) cover the rest of
// the port contract. Compare rules: PRData only in a read access cycle,
// TxByte only with TxValid, nothing while rst is low.
// =============================================================================
package uart_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int CNT_W = $clog2(UART_RX_DEPTH) + 1;

    typedef enum {K_RAL, K_IDLE, K_RX, K_THR_WR, K_RBR_RD, K_IER_WR, K_FCR_WR, K_LCR_WR, K_MCR_WR, K_SCR_WR,
                  K_DLX_WR, K_REG_WR, K_REG_RD, K_IIR_RD, K_LSR_RD, K_MSR_RD, K_WORD, K_OUT} uart_kind_t;

    class uart_item extends uvm_sequence_item;

        `uvm_object_utils(uart_item)

        // ─── Inputs ─────────────────────────────────────────────────────────
        rand logic        rst;
        rand uart_kind_t  kind;
        logic             PSel;                 // set by the driver / monitor
        logic             PEnable;
        rand logic        PWrite;
        rand logic [7:0]  PAddr;
        rand logic [31:0] PWData;
        rand logic [3:0]  PStrb;
        rand logic [7:0]  RxByte;
        rand logic        RxValid;

        // ─── Outputs ────────────────────────────────────────────────────────
        logic [31:0]      PRData;
        logic             PReady;
        logic             PSlvErr;
        logic [7:0]       TxByte;
        logic             TxValid;
        logic             Irq;

        // ─── DUT state taps (coverage only, never compared) ─────────────────
        logic [CNT_W-1:0] RxCount;
        logic             Dlab;
        logic             ThrePending;
        logic [3:0]       Ier;
        logic             FifoEn;

        // ─── Model flags (expected item only: stream check) ─────────────────
        bit               ThrWrote;             // THR write accepted this cycle
        bit               RxTaken;              // RX byte stored this cycle
        bit               RbrPopped;            // RBR read popped a byte this cycle

        function new (string name = "uart_item");
            super.new(name);
            rst = 1'b1;
            kind = K_RAL;
            PSel = 1'b0;
            PEnable = 1'b0;
            PWrite = 1'b0;
            PAddr = '0;
            PWData = '0;
            PStrb = '0;
            RxByte = '0;
            RxValid = 1'b0;
        endfunction: new

        constraint LowResetProb { rst dist {0:=2, 1:=1000}; }

        constraint KindProb
        {
            kind dist {K_RAL:=0, K_IDLE:=3, K_RX:=6, K_THR_WR:=12, K_RBR_RD:=14, K_IER_WR:=8, K_FCR_WR:=4, K_LCR_WR:=6,
                       K_MCR_WR:=3, K_SCR_WR:=3, K_DLX_WR:=5, K_REG_WR:=4, K_REG_RD:=6, K_IIR_RD:=10, K_LSR_RD:=6,
                       K_MSR_RD:=3, K_WORD:=6, K_OUT:=3};
        }

        // One rule per kind: register, direction and the lane strobe of that register
        constraint Shape
        {
            (kind == K_THR_WR) -> (PWrite && PAddr == 8'd0 && PStrb == 4'b0001);
            (kind == K_RBR_RD) -> (!PWrite && PAddr == 8'd0 && PStrb == 4'b0000);
            (kind == K_IER_WR) -> (PWrite && PAddr == 8'd1 && PStrb == 4'b0010);
            (kind == K_FCR_WR) -> (PWrite && PAddr == 8'd2 && PStrb == 4'b0100);
            (kind == K_LCR_WR) -> (PWrite && PAddr == 8'd3 && PStrb == 4'b1000);
            (kind == K_MCR_WR) -> (PWrite && PAddr == 8'd4 && PStrb == 4'b0001);
            (kind == K_SCR_WR) -> (PWrite && PAddr == 8'd7 && PStrb == 4'b1000);
            (kind == K_DLX_WR) -> (PWrite && PAddr inside {8'd0, 8'd1} && PStrb == (4'b0001 << PAddr[1:0]));
            (kind == K_REG_WR) -> (PWrite && PAddr < 8'd8 && PStrb == (4'b0001 << PAddr[1:0]));
            (kind == K_REG_RD) -> (!PWrite && PAddr < 8'd8 && PStrb == 4'b0000);
            (kind == K_IIR_RD) -> (!PWrite && PAddr == 8'd2 && PStrb == 4'b0000);
            (kind == K_LSR_RD) -> (!PWrite && PAddr == 8'd5 && PStrb == 4'b0000);
            (kind == K_MSR_RD) -> (!PWrite && PAddr == 8'd6 && PStrb == 4'b0000);
            (kind == K_WORD)   -> (PAddr inside {8'd0, 8'd4} && (PWrite ? (PStrb != 4'b0000) : (PStrb == 4'b0000)));
            (kind == K_OUT)    -> (PAddr >= 8'd8 && (PWrite || PStrb == 4'b0000));
            (kind == K_RX)     -> RxValid;
        }

        // LCR value: DLAB (bit 7 of the strobed lane 3) set in 30 % of the writes
        constraint DlabProb { (kind == K_LCR_WR) -> PWData[31] dist {1'b0:=7, 1'b1:=3}; }

        // An RX byte arrives with 5 % of the transfers (push next to pop in one cycle); with K_RX the
        // push and pop rates are about equal, so the FIFO walks between empty and full
        constraint RxProb { RxValid dist {1'b0:=19, 1'b1:=1}; }

        function bit is_transfer ();
            return (kind != K_IDLE) && (kind != K_RX);
        endfunction:is_transfer

        virtual function string convert2str();
            return $sformatf({"Inputs: rst=%0d kind=%s PSel=%0d PEnable=%0d PWrite=%0d PAddr=%0h PWData=%0h PStrb=%0h RxValid=%0d RxByte=%0h ",
                              "Outputs: PRData=%0h PReady=%0d PSlvErr=%0d TxValid=%0d TxByte=%0h Irq=%0d ",
                              "Taps: RxCount=%0d Dlab=%0d ThrePending=%0d Ier=%0h FifoEn=%0d"},
            rst, kind.name(), PSel, PEnable, PWrite, PAddr, PWData, PStrb, RxValid, RxByte,
            PRData, PReady, PSlvErr, TxValid, TxByte, Irq, RxCount, Dlab, ThrePending, Ier, FifoEn);
        endfunction:convert2str

        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // this = actual, rhs = expected. Nothing is defined while rst is low.
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            uart_item e;
            bit ok;
            if(!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a uart_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            if(!rst)
                return ok;
            ok &= chk("Irq", Irq, e.Irq);
            ok &= chk("TxValid", TxValid, e.TxValid);
            if(e.TxValid)
                ok &= chk("TxByte", TxByte, e.TxByte);
            if(PSel && PEnable)
                ok &= chk("PReady", PReady, e.PReady) & chk("PSlvErr", PSlvErr, e.PSlvErr);
            if(PSel && PEnable && !PWrite)
                ok &= chk("PRData", PRData, e.PRData);
            return ok;
        endfunction:do_compare

        virtual function void do_copy(uvm_object rhs);
            uart_item o;
            super.do_copy(rhs);
            if(!$cast(o, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a uart_item")
                return;
            end
            copy_inputs(o);
            this.PRData = o.PRData;
            this.PReady = o.PReady;
            this.PSlvErr = o.PSlvErr;
            this.TxByte = o.TxByte;
            this.TxValid = o.TxValid;
            this.Irq = o.Irq;
            this.RxCount = o.RxCount;
            this.Dlab = o.Dlab;
            this.ThrePending = o.ThrePending;
            this.Ier = o.Ier;
            this.FifoEn = o.FifoEn;
            this.ThrWrote = o.ThrWrote;
            this.RxTaken = o.RxTaken;
            this.RbrPopped = o.RbrPopped;
        endfunction:do_copy

        function void copy_inputs (uart_item o);
            this.rst = o.rst;
            this.kind = o.kind;
            this.PSel = o.PSel;
            this.PEnable = o.PEnable;
            this.PWrite = o.PWrite;
            this.PAddr = o.PAddr;
            this.PWData = o.PWData;
            this.PStrb = o.PStrb;
            this.RxByte = o.RxByte;
            this.RxValid = o.RxValid;
        endfunction:copy_inputs

    endclass:uart_item

endpackage:uart_item_pkg
