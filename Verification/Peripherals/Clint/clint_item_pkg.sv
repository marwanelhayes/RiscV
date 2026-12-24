// Used by clint_interface, clint_monitor_pkg, clint_predictor_pkg, clint_scoreboard_pkg, clint_seq_pkg and clint_subscriber_pkg.
package clint_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import apb_item_pkg::*;

    typedef enum {K_MSIP_W, K_MSIP_R, K_CMP_LO_W, K_CMP_LO_R, K_CMP_HI_W, K_CMP_HI_R,
                  K_TIME_LO_W, K_TIME_LO_R, K_TIME_HI_W, K_TIME_HI_R, K_UNMAPPED} clint_kind_t;

    // Used by clint_interface, clint_predictor, clint_scoreboard and clint_subscriber as the sample of one clock cycle.
    class clint_item extends uvm_sequence_item;

        `uvm_object_utils(clint_item)

        // Constructs the item.
        function new (string name = "clint_item");
            super.new(name);
        endfunction:new

        logic               rst;
        bit                 PSplit, rtc_i;
        logic               PSel, PEnable, PWrite;
        logic [15:0]        PAddr;
        logic [31:0]        PWData;
        logic [3:0]         PStrb;
        logic [31:0]        PRData;
        logic               PReady, PSlvErr;
        logic               MTimerIrq, MSoftIrq;
        logic [63:0]        MTime;

        bit chk_rdata = 0;

        // Returns the item fields as a string.
        virtual function string convert2str();
            return $sformatf("Inputs: rst=%0d PSel=%0d PEnable=%0d PWrite=%0d PAddr=%04h PWData=%08h PStrb=%04b Outputs: PRData=%08h PReady=%0d PSlvErr=%0d MTimerIrq=%0d MSoftIrq=%0d MTime=%016h",
                             rst, PSel, PEnable, PWrite, PAddr, PWData, PStrb, PRData, PReady, PSlvErr, MTimerIrq, MSoftIrq, MTime);
        endfunction:convert2str

        // Compares one field, logs a mismatch and returns whether the two values are equal.
        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // Compares the output fields of this actual item against the expected item rhs.
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            clint_item e;
            bit ok;
            if(!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a clint_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            ok &= chk("MTime", MTime, e.MTime);
            ok &= chk("MTimerIrq", MTimerIrq, e.MTimerIrq) & chk("MSoftIrq", MSoftIrq, e.MSoftIrq);
            ok &= chk("PReady", PReady, e.PReady) & chk("PSlvErr", PSlvErr, e.PSlvErr);
            if(e.chk_rdata)
                ok &= chk("PRData", PRData, e.PRData);
            return ok;
        endfunction:do_compare

        // Copies all fields of rhs into this item.
        virtual function void do_copy(uvm_object rhs);
            clint_item r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a clint_item")
                return;
            end
            rst = r.rst;
            PSplit = r.PSplit;
            rtc_i = r.rtc_i;
            PSel = r.PSel;
            PEnable = r.PEnable;
            PWrite = r.PWrite;
            PAddr = r.PAddr;
            PWData = r.PWData;
            PStrb = r.PStrb;
            PRData = r.PRData;
            PReady = r.PReady;
            PSlvErr = r.PSlvErr;
            MTimerIrq = r.MTimerIrq;
            MSoftIrq = r.MSoftIrq;
            MTime = r.MTime;
            chk_rdata = r.chk_rdata;
        endfunction:do_copy

        // Copies the input fields of r into this item.
        function void copy_inputs(clint_item r);
            rst = r.rst;
            PSplit = r.PSplit;
            rtc_i = r.rtc_i;
            PSel = r.PSel;
            PEnable = r.PEnable;
            PWrite = r.PWrite;
            PAddr = r.PAddr;
            PWData = r.PWData;
            PStrb = r.PStrb;
        endfunction:copy_inputs

    endclass:clint_item

    // Used by the CLINT virtual sequences as the constrained APB transfer.
    class clint_xfer extends apb_item;

        `uvm_object_utils(clint_xfer)

        // Constructs the item.
        function new (string name = "clint_xfer");
            super.new(name);
        endfunction:new

        rand clint_kind_t kind;

        constraint KindProb
        {
            kind dist {K_MSIP_W:=6, K_MSIP_R:=4, K_CMP_LO_W:=8, K_CMP_LO_R:=4, K_CMP_HI_W:=8, K_CMP_HI_R:=4,
                       K_TIME_LO_W:=6, K_TIME_LO_R:=6, K_TIME_HI_W:=4, K_TIME_HI_R:=6, K_UNMAPPED:=10};
        }

        constraint Aligned { PAddr[1:0] == 2'b00; }
        constraint Target
        {
            kind inside {K_MSIP_W,   K_MSIP_R}   -> PAddr == 32'h0000;
            kind inside {K_CMP_LO_W, K_CMP_LO_R} -> PAddr == 32'h4000;
            kind inside {K_CMP_HI_W, K_CMP_HI_R} -> PAddr == 32'h4004;
            kind inside {K_TIME_LO_W, K_TIME_LO_R} -> PAddr == 32'hBFF8;
            kind inside {K_TIME_HI_W, K_TIME_HI_R} -> PAddr == 32'hBFFC;
            !(PAddr inside {32'h0000, 32'h4000, 32'h4004, 32'hBFF8, 32'hBFFC}) <-> kind == K_UNMAPPED;
        }
        constraint Unmapped
        {
            kind == K_UNMAPPED -> PAddr dist {32'h0004:=2, 32'h3FFC:=2, 32'h4008:=2, 32'hBFF4:=2, 32'hC000:=2, 32'hFFFC:=2,
                                              [32'h0008:32'hFFF8]:/6};
        }
        constraint Direction
        {
            kind inside {K_MSIP_W, K_CMP_LO_W, K_CMP_HI_W, K_TIME_LO_W, K_TIME_HI_W} -> PWrite == 1'b1;
            kind inside {K_MSIP_R, K_CMP_LO_R, K_CMP_HI_R, K_TIME_LO_R, K_TIME_HI_R} -> PWrite == 1'b0;
        }
        constraint Strobes { PWrite -> PStrb dist {4'hF:=6, [4'h0:4'hE]:/4}; }
        constraint Data { PWData dist {32'h0000_0000:=2, 32'hFFFF_FFFF:=2, [32'h0:32'hFFFF_FFFF]:/6}; }

        // Returns the item fields as a string.
        virtual function string convert2str ();
            return {"kind=", kind.name(), " ", super.convert2str()};
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            clint_xfer r;
            super.do_copy(rhs);
            if(!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not a clint_xfer")
            kind = r.kind;
        endfunction:do_copy

    endclass:clint_xfer

endpackage:clint_item_pkg
