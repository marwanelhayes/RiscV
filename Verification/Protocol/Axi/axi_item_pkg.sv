// Used by axi_agent_interface, axi_agent_pkg and the block item packages.
package axi_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int AXI_DW = FINAL_DATA_WIDTH;
    localparam int AXI_AW = SOC_ADDR_WIDTH;
    localparam int AXI_DB = AXI_DW / 8;
    localparam int AXI_IDW = 16;

    typedef enum {AXI_DONE, AXI_ADDR, AXI_RESP} axi_event_t;

    // Used by axi_agent as one AXI access, and by the block items as their base class.
    class axi_item extends uvm_sequence_item;

        `uvm_object_utils(axi_item)

        // Constructs the item.
        function new (string name = "axi_item");
            super.new(name);
        endfunction:new

        rand bit                          write;
        rand bit [AXI_AW-1:0]             addr;
        rand bit [7:0]                    len;
        rand bit [CACHE_AXI_SIZE-1:0]     size;
        rand axi_burst_t                  burst;
        rand bit [AXI_DW-1:0]             wdata [$];
        bit [AXI_DB-1:0]                  wstrb [$];
        rand int unsigned                 aw_delay;
        rand int unsigned                 w_delay;
        rand int unsigned                 w_gap;
        rand int unsigned                 b_delay;
        rand int unsigned                 rready_pct;
        rand bit                          bready_early;
        bit                               ready_after_valid;
        axi_item                          pair;
        axi_item                          next_wr;

        axi_resp_t                        resp [$];
        bit [AXI_DW-1:0]                  rdata [$];
        bit                               overlapped;

        bit [AXI_IDW-1:0]                 id;
        bit [AXI_IDW-1:0]                 rsp_id [$];
        axi_event_t                       ev;
        int unsigned                      uid;
        bit                               queued;
        bit                               done;
        bit                               aborted;
        bit                               legal_limits;
        bit                               w_junk;
        int unsigned                      r_stall;
        int unsigned                      r_stall_beat;
        int unsigned                      rlast_beats;
        bit                               has_addr;
        bit                               has_last;
        bit                               resp_seen;

        constraint LegalBurst
        {
            legal_limits -> burst inside {FIXED, INCR, WRAP};
            (legal_limits && burst == FIXED) -> len <= 15;
            (legal_limits && burst == WRAP) -> len inside {1, 3, 7, 15};
            (legal_limits && burst == WRAP) -> (addr & ((1 << size) - 1)) == 0;
            (legal_limits && burst == INCR) -> (addr % 4096) - (addr % (1 << size)) + ((len + 1) << size) <= 4096;
        }

        constraint BreadyProb { bready_early dist {1'b1 := 1, 1'b0 := 3}; }
        constraint SizeLegal  { size <= $clog2(AXI_DB); }
        constraint WriteData  { wdata.size() == (write ? len + 1 : 0); }
        constraint Timing
        {
            aw_delay inside {[0:3]};
            w_delay inside {[0:3]};
            w_gap dist {0 := 70, [1:2] :/ 30};
            b_delay inside {[0:2]};
            rready_pct inside {25, 50, 100};
        }

        // Stores the address phase of a monitored access.
        function void set_address (bit wr, bit [AXI_AW-1:0] a, bit [7:0] l, bit [CACHE_AXI_SIZE-1:0] s, axi_burst_t b);
            write = wr;
            addr = a;
            len = l;
            size = s;
            burst = b;
        endfunction:set_address

        // Returns the address of beat i of the burst.
        function bit [AXI_AW-1:0] beat_addr (int unsigned i);
            bit [AXI_AW-1:0] total;
            bit [AXI_AW-1:0] low;
            if (burst == FIXED || i == 0)
                return addr;
            if (burst == WRAP)
            begin
                total = (AXI_AW'(len) + AXI_AW'(1)) << size;
                low = addr - addr % total;
                return low + (addr - low + (AXI_AW'(i) << size)) % total;
            end
            return (addr & ~AXI_AW'((1 << size) - 1)) + AXI_AW'(i << size);
        endfunction:beat_addr

        // Returns the item fields as a string.
        virtual function string convert2str ();
            string s;
            s = $sformatf("%s addr=%0h len=%0d size=%0d burst=%s", write ? "WR" : "RD", addr, len, size, burst.name());
            foreach (wdata[i])
                s = {s, $sformatf(" w%0d=%0h/%0h", i, wdata[i], wstrb[i])};
            foreach (resp[i])
                s = {s, $sformatf(" r%0d=%s", i, resp[i].name())};
            foreach (rdata[i])
                s = {s, $sformatf(" d%0d=%0h", i, rdata[i])};
            return s;
        endfunction:convert2str

        // Copies all fields of rhs into this item.
        virtual function void do_copy (uvm_object rhs);
            axi_item r;
            super.do_copy(rhs);
            if (!$cast(r, rhs))
                `uvm_fatal(get_type_name(), "rhs is not an axi_item")
            write = r.write;
            addr = r.addr;
            len = r.len;
            size = r.size;
            burst = r.burst;
            wdata = r.wdata;
            wstrb = r.wstrb;
            aw_delay = r.aw_delay;
            w_delay = r.w_delay;
            w_gap = r.w_gap;
            b_delay = r.b_delay;
            rready_pct = r.rready_pct;
            bready_early = r.bready_early;
            ready_after_valid = r.ready_after_valid;
            pair = r.pair;
            next_wr = r.next_wr;
            resp = r.resp;
            rdata = r.rdata;
            overlapped = r.overlapped;
            id = r.id;
            rsp_id = r.rsp_id;
            ev = r.ev;
            uid = r.uid;
            queued = r.queued;
            done = r.done;
            aborted = r.aborted;
            legal_limits = r.legal_limits;
            w_junk = r.w_junk;
            r_stall = r.r_stall;
            r_stall_beat = r.r_stall_beat;
            rlast_beats = r.rlast_beats;
            has_addr = r.has_addr;
            has_last = r.has_last;
            resp_seen = r.resp_seen;
        endfunction:do_copy

    endclass:axi_item

endpackage:axi_item_pkg
