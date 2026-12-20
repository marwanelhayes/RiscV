// Used by uart_agent_pkg, uart_driver_pkg, uart_monitor_pkg, uart_predictor_pkg, uart_seq_pkg and uart_subscriber_pkg.
package uart_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int CNT_W = $clog2(UART_RX_DEPTH) + 1;

    typedef enum {K_RAL, K_IDLE, K_RX, K_THR_WR, K_RBR_RD, K_IER_WR, K_FCR_WR, K_LCR_WR, K_MCR_WR, K_SCR_WR,
                  K_DLX_WR, K_REG_WR, K_REG_RD, K_IIR_RD, K_LSR_RD, K_MSR_RD, K_WORD, K_OUT} uart_kind_t;

    // Used by uart_driver_pkg, uart_monitor_pkg and uart_seq_pkg as the transaction item.
    class uart_item extends uvm_sequence_item;

        `uvm_object_utils(uart_item)

        rand logic        rst;
        rand uart_kind_t  kind;
        logic             PSel;
        logic             PEnable;
        rand logic        PWrite;
        rand logic [7:0]  PAddr;
        rand logic [31:0] PWData;
        rand logic [3:0]  PStrb;
        rand logic [7:0]  RxByte;
        rand logic        RxValid;

        logic [31:0]      PRData;
        logic             PReady;
        logic             PSlvErr;
        logic [7:0]       TxByte;
        logic             TxValid;
        logic             Irq;

        logic [CNT_W-1:0] RxCount;
        logic             Dlab;
        logic             ThrePending;
        logic [3:0]       Ier;
        logic             FifoEn;

        bit               ThrWrote;
        bit               RxTaken;
        bit               RbrPopped;

        // Creates the item with its name.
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

        constraint DlabProb { (kind == K_LCR_WR) -> PWData[31] dist {1'b0:=7, 1'b1:=3}; }

        constraint RxProb { RxValid dist {1'b0:=19, 1'b1:=1}; }

        // Returns 1 when the item is a transfer, that is neither an idle nor an RX cycle.
        function bit is_transfer ();
            return (kind != K_IDLE) && (kind != K_RX);
        endfunction:is_transfer

        // Formats the item fields as one text line for logs.
        virtual function string convert2str();
            return $sformatf({"Inputs: rst=%0d kind=%s PSel=%0d PEnable=%0d PWrite=%0d PAddr=%0h PWData=%0h PStrb=%0h RxValid=%0d RxByte=%0h ",
                              "Outputs: PRData=%0h PReady=%0d PSlvErr=%0d TxValid=%0d TxByte=%0h Irq=%0d ",
                              "Taps: RxCount=%0d Dlab=%0d ThrePending=%0d Ier=%0h FifoEn=%0d"},
            rst, kind.name(), PSel, PEnable, PWrite, PAddr, PWData, PStrb, RxValid, RxByte,
            PRData, PReady, PSlvErr, TxValid, TxByte, Irq, RxCount, Dlab, ThrePending, Ier, FifoEn);
        endfunction:convert2str

        // Logs a mismatch and returns 0 when actual and expected differ, otherwise returns 1.
        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // Compares actual (this) with expected (rhs) field by field and returns 1 when they match.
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

        // Copies all fields of another UART item into this one.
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

        // Copies only the driven input fields of another UART item.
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
