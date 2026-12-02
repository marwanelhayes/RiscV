// =============================================================================
// plic_item_pkg.sv
// -----------------------------------------------------------------------------
// One PLIC bench item. Driver side: one APB transfer (setup + access) or one
// level change of the source lines. Monitor side: one clock cycle of the bus,
// the source lines and the outputs.
//
// Kinds (K_<NAME>) pick the stimulus class; the constraints turn a kind into
// an offset of the register map in the block card (B7 W3b) and the PLIC spec.
// "Right" and "wrong" complete are relative to the ID the sequence last
// claimed on that context (ClaimedId0/1, set by the sequence, not random).
//
// do_compare (this = actual, rhs = expected): the interrupt outputs every
// cycle; PReady / PSlvErr whenever PSel; PRData only in the access phase of
// a read (APB: read data is valid in the access phase).
// =============================================================================
package plic_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int PLIC_OFF_W = 26;

    typedef enum
    {
        K_PRIORITY,         // write a source priority
        K_ENABLE,           // write the enable word of a context
        K_THRESHOLD,        // write the threshold of a context
        K_CLAIM,            // read claim/complete of a context
        K_COMPLETE_RIGHT,   // write the ID the sequence last claimed on that context
        K_COMPLETE_WRONG,   // write any other ID
        K_READBACK,         // read priority / pending (read or write) / enable / threshold
        K_UNMAPPED,         // offsets without a register: read 0, write ignored
        K_LEVEL             // no transfer, new source line levels
    } plic_kind_t;

    // =========================================================================
    // plic_item: stimulus and observation of the PLIC bench
    // =========================================================================
    class plic_item extends uvm_sequence_item;

        `uvm_object_utils(plic_item)

        // ─── Stimulus (DUT inputs and the choice that shapes them) ─────────
        rand plic_kind_t                 Kind;
        rand bit                         Ctx;           // context 0 = M, 1 = S
        rand bit [4:0]                   Src;           // source ID 1..PLIC_SOURCES
        rand bit [4:0]                   CompId;        // ID written by a complete
        rand bit [1:0]                   RdSel;         // K_READBACK: 0 priority, 1 pending, 2 enable, 3 threshold
        rand bit                         rst;           // 1 = normal operation (reset is active low)
        rand bit                         PWrite;
        rand bit [PLIC_OFF_W-1:0]        PAddr;
        rand bit [31:0]                  PWData;
        rand bit [3:0]                   PStrb;
        rand bit [PLIC_SOURCES:1]        IrqSources;
        bit      [4:0]                   ClaimedId0;    // last ID claimed on context 0 (set by the sequence)
        bit      [4:0]                   ClaimedId1;

        // ─── Bus phase (monitor sets, driver sets both for one transfer) ──
        bit                              PSel;
        bit                              PEnable;

        // ─── DUT outputs ──────────────────────────────────────────────────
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

        // Offsets: priority 0x4*id, pending 0x1000, enable 0x2000 + 0x80*c,
        // threshold 0x200000 + 0x1000*c, claim/complete 0x200004 + 0x1000*c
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
            (Kind == K_READBACK) -> (RdSel == 1 -> (PAddr == 26'h001000));      // pending is read-only: a write is ignored
            (Kind == K_READBACK) -> (RdSel == 2 -> (!PWrite && PAddr == (26'h002000 + (Ctx ? 26'h80 : 26'h0))));
            (Kind == K_READBACK) -> (RdSel == 3 -> (!PWrite && PAddr == (26'h200000 + (Ctx ? 26'h1000 : 26'h0))));
        }
        // Gaps, reserved source 0, enable word 1, offsets past the last context
        constraint UnmappedMap
        {
            (Kind == K_UNMAPPED) -> (PAddr inside {26'h0, 26'h80, 26'h1004, 26'h2004, 26'h2100, 26'h200008,
                                                    26'h201008, 26'h202000, 26'h3FFFFFC});
        }
        constraint LevelMap     { (Kind == K_LEVEL) -> (!PWrite && PAddr == '0); }
        constraint Strobes
        {
            PWrite  -> PStrb dist {4'hF := 8, [4'h0:4'hE] :/ 2};    // APB4: PSTRB is low for reads
            !PWrite -> (PStrb == 4'h0);
        }

        function new (string name = "plic_item");
            super.new(name);
        endfunction:new

        virtual function string convert2str();
            return $sformatf("kind=%s rst=%b sel=%b en=%b wr=%b addr=%h wdata=%h strb=%h irq=%h | rdata=%h rdy=%b err=%b mei=%b sei=%b",
                             Kind.name(), rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, IrqSources,
                             PRData, PReady, PSlvErr, MExtIrq, SExtIrq);
        endfunction:convert2str

        function bit chk (string name, logic [31:0] act, logic [31:0] exp);
            if (act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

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
