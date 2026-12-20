// Used by plic_monitor_pkg, plic_predictor_pkg, plic_reg_block_pkg, plic_subscriber_pkg and plic_top.
package plic_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int PLIC_OFF_W = 26;

    typedef enum
    {
        K_PRIORITY,
        K_ENABLE,
        K_THRESHOLD,
        K_CLAIM,
        K_COMPLETE_RIGHT,
        K_COMPLETE_WRONG,
        K_READBACK,
        K_UNMAPPED,
        K_LEVEL
    } plic_kind_t;

    // Used by plic_agent_pkg, plic_predictor_pkg, plic_seq_pkg and plic_subscriber_pkg as the transaction item.
    class plic_item extends uvm_sequence_item;

        `uvm_object_utils(plic_item)

        rand plic_kind_t                 Kind;
        rand bit                         Ctx;
        rand bit [4:0]                   Src;
        rand bit [4:0]                   CompId;
        rand bit [1:0]                   RdSel;
        rand bit                         rst;
        rand bit                         PWrite;
        rand bit [PLIC_OFF_W-1:0]        PAddr;
        rand bit [31:0]                  PWData;
        rand bit [3:0]                   PStrb;
        rand bit [PLIC_SOURCES:1]        IrqSources;
        bit      [4:0]                   ClaimedId0;
        bit      [4:0]                   ClaimedId1;

        bit                              PSel;
        bit                              PEnable;

        logic [31:0]                     PRData;
        logic                            PReady;
        logic                            PSlvErr;
        logic                            MExtIrq;
        logic                            SExtIrq;

        constraint KindProb
        {
            Kind dist {K_PRIORITY := 3, K_ENABLE := 3, K_THRESHOLD := 2, K_CLAIM := 4, K_COMPLETE_RIGHT := 3,
                       K_COMPLETE_WRONG := 1, K_READBACK := 2, K_UNMAPPED := 1, K_LEVEL := 3};
        }
        constraint LowResetProb { rst dist {1'b1 := 199, 1'b0 := 1}; }
        constraint SrcRange     { Src inside {[1:PLIC_SOURCES]}; }
        constraint SparseLines  { soft (Kind == K_LEVEL) -> ($countones(IrqSources) <= 6); }

        constraint PriorityMap  { (Kind == K_PRIORITY)  -> (PWrite && PAddr == {{(PLIC_OFF_W-7){1'b0}}, Src, 2'b00}); }
        constraint EnableMap    { (Kind == K_ENABLE)    -> (PWrite && PAddr == (26'h002000 + (Ctx ? 26'h80 : 26'h0))); }
        constraint ThresholdMap { (Kind == K_THRESHOLD) -> (PWrite && PAddr == (26'h200000 + (Ctx ? 26'h1000 : 26'h0))); }
        constraint ClaimMap     { (Kind == K_CLAIM)     -> (!PWrite && PAddr == (26'h200004 + (Ctx ? 26'h1000 : 26'h0))); }
        constraint CompleteMap
        {
            (Kind inside {K_COMPLETE_RIGHT, K_COMPLETE_WRONG}) -> (PWrite && PAddr == (26'h200004 + (Ctx ? 26'h1000 : 26'h0)) &&
                                                                  PWData == {27'b0, CompId});
            (Kind == K_COMPLETE_RIGHT) -> (CompId == (Ctx ? ClaimedId1 : ClaimedId0));
            (Kind == K_COMPLETE_WRONG) -> (CompId != (Ctx ? ClaimedId1 : ClaimedId0));
        }
        constraint ReadbackMap
        {
            (Kind == K_READBACK) -> (RdSel == 0 -> (!PWrite && PAddr == {{(PLIC_OFF_W-7){1'b0}}, Src, 2'b00}));
            (Kind == K_READBACK) -> (RdSel == 1 -> (PAddr == 26'h001000));
            (Kind == K_READBACK) -> (RdSel == 2 -> (!PWrite && PAddr == (26'h002000 + (Ctx ? 26'h80 : 26'h0))));
            (Kind == K_READBACK) -> (RdSel == 3 -> (!PWrite && PAddr == (26'h200000 + (Ctx ? 26'h1000 : 26'h0))));
        }
        constraint UnmappedMap
        {
            (Kind == K_UNMAPPED) -> (PAddr inside {26'h0, 26'h80, 26'h1004, 26'h2004, 26'h2100, 26'h200008,
                                                    26'h201008, 26'h202000, 26'h3FFFFFC});
        }
        constraint LevelMap     { (Kind == K_LEVEL) -> (!PWrite && PAddr == '0); }
        constraint Strobes
        {
            PWrite  -> PStrb dist {4'hF := 8, [4'h0:4'hE] :/ 2};
            !PWrite -> (PStrb == 4'h0);
        }

        // Creates the item with its name.
        function new (string name = "plic_item");
            super.new(name);
        endfunction:new

        // Formats the item fields as one text line for logs.
        virtual function string convert2str();
            return $sformatf("kind=%s rst=%b sel=%b en=%b wr=%b addr=%h wdata=%h strb=%h irq=%h | rdata=%h rdy=%b err=%b mei=%b sei=%b",
                             Kind.name(), rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, IrqSources,
                             PRData, PReady, PSlvErr, MExtIrq, SExtIrq);
        endfunction:convert2str

        // Logs a mismatch and returns 0 when actual and expected differ, otherwise returns 1.
        function bit chk (string name, logic [31:0] act, logic [31:0] exp);
            if (act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // Compares this item with another, returning 1 when all fields match.
        virtual function bit do_compare (uvm_object rhs, uvm_comparer comparer);
            plic_item e;
            bit ok;
            if (!$cast(e, rhs))
                return 0;
            ok = chk("MExtIrq", MExtIrq, e.MExtIrq) & chk("SExtIrq", SExtIrq, e.SExtIrq);
            if (rst && PSel)
                ok &= chk("PReady", PReady, e.PReady) & chk("PSlvErr", PSlvErr, e.PSlvErr);
            if (rst && PSel && PEnable && !PWrite)
                ok &= chk("PRData", PRData, e.PRData);
            return ok;
        endfunction:do_compare

        // Copies all fields of another PLIC item into this one.
        virtual function void do_copy (uvm_object rhs);
            plic_item o;
            if (!$cast(o, rhs))
                `uvm_fatal(get_type_name(), "Expected a plic_item")
            super.do_copy(rhs);
            Kind = o.Kind;
            Ctx = o.Ctx;
            Src = o.Src;
            CompId = o.CompId;
            RdSel = o.RdSel;
            rst = o.rst;
            PWrite = o.PWrite;
            PAddr = o.PAddr;
            PWData = o.PWData;
            PStrb = o.PStrb;
            IrqSources = o.IrqSources;
            ClaimedId0 = o.ClaimedId0;
            ClaimedId1 = o.ClaimedId1;
            PSel = o.PSel;
            PEnable = o.PEnable;
            PRData = o.PRData;
            PReady = o.PReady;
            PSlvErr = o.PSlvErr;
            MExtIrq = o.MExtIrq;
            SExtIrq = o.SExtIrq;
        endfunction:do_copy

    endclass:plic_item

endpackage:plic_item_pkg
