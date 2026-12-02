// =============================================================================
// bus_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// SoC bus functional coverage: one covergroup sampled on every monitored item.
//
// Region and hole kinds come from the card's address map (bus_predictor_pkg);
// the RV64 split kinds from the APB transfers the monitor saw on the device
// ports. See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package bus_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import bus_item_pkg::*;
    import bus_predictor_pkg::*;

    typedef enum {SK_NONE, SK_SINGLE_LO, SK_SINGLE_HI, SK_DOUBLE} split_kind_t;
    typedef enum {BK_SINGLE, BK_INCR, BK_FIXED} burst_kind_t;

    class bus_subscriber extends uvm_subscriber #(bus_item);

        `uvm_component_param_utils(bus_subscriber)

        bus_item     sub_item;
        bus_region_t smp_region;
        hole_kind_t  smp_hole;
        split_kind_t smp_split;
        burst_kind_t smp_burst;
        axi_resp_t   smp_resp;
        bit [1:0]    smp_boff;      // byte offset PADDR[1:0] of a device read
        bit [1:0]    smp_devidx;    // device of the first APB transfer
        bit          smp_rdev;      // single-beat device read
        bit          smp_dev;       // the access went to an APB device (single beat, no error)

        // ── Functional coverage model ────────────────────────────────────────
        // Sampled out of reset (rst==1 is normal operation) except the reset bin.
        covergroup cvr_grp();

            Reset_cg: coverpoint sub_item.rst { bins pulse = {0}; bins normal = {1}; }

            // Target of the address: every region, I/O gaps and holes
            Region_cg: coverpoint smp_region iff(sub_item.rst)
            {
                bins dram = {R_DRAM};
                bins rom = {R_ROM};
                bins finisher = {R_FINISHER};
                bins clint = {R_CLINT};
                bins plic = {R_PLIC};
                bins uart = {R_UART};
                bins io_gap = {R_IO_GAP};
                bins hole = {R_HOLE};
            }

            Rw_cg: coverpoint sub_item.write iff(sub_item.rst) { bins rd = {0}; bins wr = {1}; }

            // Beat size; the 8-byte size exists only on the RV64 bus
            Size_cg: coverpoint sub_item.size iff(sub_item.rst)
            {
                bins b1 = {0};
                bins b2 = {1};
                bins b4 = {2};
                bins b8 = {[0:3]} with (item == 3 && FINAL_DATA_WIDTH == 64);
            }

            Burst_cg: coverpoint smp_burst iff(sub_item.rst)
            {
                bins single = {BK_SINGLE};
                bins incr = {BK_INCR};
                bins fixed = {BK_FIXED};
            }

            Len_cg: coverpoint sub_item.len iff(sub_item.rst)
            {
                bins l1 = {0};
                bins l2 = {1};
                bins l3_4 = {[2:3]};
                bins l5_8 = {[4:7]};
                bins l9_16 = {[8:15]};
                bins l17_64 = {[16:63]};
            }

            // Holes outside the I/O window (DECERR) and gaps inside it (SLVERR)
            Hole_cg: coverpoint smp_hole iff(sub_item.rst && (smp_region == R_HOLE || smp_region == R_IO_GAP))
            {
                bins below_rom = {HK_LOW};
                bins rom_to_io = {HK_ROM_IO};
                bins after_io = {HK_MID};
                bins above_dram = {HK_HIGH};
                bins fin_clint = {HK_FIN_CLINT};
                bins clint_plic = {HK_CLINT_PLIC};
                bins uart_tail = {HK_UART_TAIL};
            }

            Resp_cg: coverpoint smp_resp iff(sub_item.rst)
            {
                bins okay = {AXI_OKAY};
                bins slverr = {AXI_SLVERR};
                bins decerr = {AXI_DECERR};
            }

            // APB transfers of a single-beat device access (RV32: always one, lower lane)
            Split_cg: coverpoint smp_split iff(sub_item.rst && smp_dev)
            {
                bins single_lo = {SK_SINGLE_LO};
                bins single_hi = {SK_NONE, SK_SINGLE_LO, SK_SINGLE_HI, SK_DOUBLE} with (item == SK_SINGLE_HI && FINAL_DATA_WIDTH == 64);
                bins both = {SK_NONE, SK_SINGLE_LO, SK_SINGLE_HI, SK_DOUBLE} with (item == SK_DOUBLE && FINAL_DATA_WIDTH == 64);
            }

            // Byte offset of a single-beat device read (UART byte registers, side effects)
            DevIdx_cg: coverpoint smp_devidx iff(sub_item.rst && smp_rdev)
            {
                bins finisher = {0};
                bins clint = {1};
                bins plic = {2};
                bins uart = {3};
            }
            ByteOff_cg: coverpoint smp_boff iff(sub_item.rst && smp_rdev) { bins o0 = {0}; bins o1 = {1}; bins o2 = {2}; bins o3 = {3}; }
            Dev_x_ByteOff_cx: cross DevIdx_cg, ByteOff_cg;

            Region_x_Rw_cx: cross Region_cg, Rw_cg;
            Region_x_Size_cx: cross Region_cg, Size_cg;
            Region_x_Burst_cx: cross Region_cg, Burst_cg;
            Hole_x_Rw_cx: cross Hole_cg, Rw_cg;
            Split_x_Rw_cx: cross Split_cg, Rw_cg;

            // The map fixes the response of each region: DRAM OKAY; ROM OKAY (read) or SLVERR (write);
            // devices OKAY (single beat) or SLVERR (burst); I/O gap SLVERR; hole DECERR
            Region_x_Resp_cx: cross Region_cg, Resp_cg
            {
                ignore_bins dram_err = binsof(Region_cg.dram) && (binsof(Resp_cg.slverr) || binsof(Resp_cg.decerr));
                ignore_bins rom_decerr = binsof(Region_cg.rom) && binsof(Resp_cg.decerr);
                ignore_bins dev_decerr = (binsof(Region_cg.finisher) || binsof(Region_cg.clint) ||
                                          binsof(Region_cg.plic) || binsof(Region_cg.uart)) && binsof(Resp_cg.decerr);
                ignore_bins gap_ok_decerr = binsof(Region_cg.io_gap) && (binsof(Resp_cg.okay) || binsof(Resp_cg.decerr));
                ignore_bins hole_ok_slverr = binsof(Region_cg.hole) && (binsof(Resp_cg.okay) || binsof(Resp_cg.slverr));
            }

        endgroup:cvr_grp

        function new (string name = "bus_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cvr_grp = new();
        endfunction:new

        virtual function void write (bus_item t);
            sub_item = t;
            smp_region = region_of(t.addr);
            smp_hole = hole_of(t.addr);
            smp_resp = (t.resp.size() != 0) ? t.resp[0] : AXI_OKAY;
            if (t.len == 0)
                smp_burst = BK_SINGLE;
            else
                smp_burst = (t.burst == FIXED) ? BK_FIXED : BK_INCR;
            smp_dev = (smp_region inside {R_FINISHER, R_CLINT, R_PLIC, R_UART}) && t.len == 0;
            smp_rdev = smp_dev && !t.write;
            smp_boff = (t.apb.size() != 0) ? t.apb[0].off[1:0] : 2'b00;
            smp_devidx = (t.apb.size() != 0) ? t.apb[0].dev : 2'b00;
            if (t.apb.size() == 2)
                smp_split = SK_DOUBLE;
            else if (t.apb.size() == 1 && t.apb[0].off[2])
                smp_split = (FINAL_DATA_WIDTH == 64) ? SK_SINGLE_HI : SK_SINGLE_LO;
            else if (t.apb.size() == 1)
                smp_split = SK_SINGLE_LO;
            else
                smp_split = SK_NONE;
            cvr_grp.sample();
        endfunction:write

    endclass:bus_subscriber

endpackage:bus_subscriber_pkg
