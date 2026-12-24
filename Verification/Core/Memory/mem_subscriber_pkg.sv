// Used by mem_env_pkg.
package mem_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mem_item_pkg::*;
    import shared_pkg::*;

    // Used by mem_env as the subscriber type.
    class mem_subscriber extends uvm_subscriber #(mem_item);

        `uvm_component_utils(mem_subscriber)


        mem_item sub_item;

        localparam int MAX_LEVEL = (FINAL_DATA_WIDTH == 64) ? 4 : 1;

        int ml_bins [];
        int mis_bins [];
        mis_kind_t MisCls;
        typedef enum int {FPM_NONE, FPM_FLW, FPM_FLD, FPM_FSD} fp_mem_t;
        bit FpWordOffset4;
        fp_mem_t FpMemKind;
        int MisCode;
        int va_bins [];
        bit [1:0] AxiSeen;
        bit PrevRst;
        logic [5:0] PrevBusy;
        logic [5:0] ResetState;


        covergroup cvr_grp();

            LoadSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.MemReadM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins lb = {B};
                bins lh = {HW};
                bins lw = {W};
                bins lbu = {BU};
                bins lhu = {HWU};
                bins lwu = {WU} with (FINAL_DATA_WIDTH == 64);
                bins ld  = {D}  with (FINAL_DATA_WIDTH == 64);
            }
            StoreSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.MemWriteM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins sb = {B};
                bins sh = {HW};
                bins sw = {W};
                bins sd = {D} with (FINAL_DATA_WIDTH == 64);
            }
            Lane_cg: coverpoint sub_item.ALUOutM[$clog2(FINAL_DATA_WIDTH/8)-1:0] iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins lane[] = {[0:(FINAL_DATA_WIDTH/8)-1]};
            }

            AmoOp_cg: coverpoint sub_item.AmoOpM iff(sub_item.rst && sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM);
            AmoSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins w = {W};
                bins d = {D} with (FINAL_DATA_WIDTH == 64);
            }

            AmoRefill_cg: coverpoint AxiSeen[0] iff(sub_item.rst && sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM && !sub_item.DataExcM)
            {
                bins hit    = {0};
                bins refill = {1};
            }
            AmoOp_x_Size_x_Refill_cx: cross AmoOp_cg, AmoSize_cg, AmoRefill_cg;
            FenceI_cg: coverpoint AxiSeen[1] iff(sub_item.rst && sub_item.ValidM && (sub_item.FenceIM === 1'b1) && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins clean = {0};
                bins dirty = {1};
            }
            ResetBusy_cg: coverpoint ResetState
            {
                wildcard bins refill    = {6'b?????1};
                wildcard bins walk      = {6'b????1?};
                wildcard bins amo_write = {6'b???1??};
                wildcard bins uncached  = {6'b??1???};
                wildcard bins fencei    = {6'b?1????};
                wildcard bins split     = {6'b1?????};
            }
            PmpType_cg: coverpoint sub_item.PmpCfg[0][4:3] iff(sub_item.rst && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) &&
                !sub_item.AmoM && !sub_item.StallW && !sub_item.TrapPendingM && (sub_item.SatpMode == Bare));
            PmpPerm_cg: coverpoint sub_item.PmpCfg[0][1:0] iff(sub_item.rst)
            {
                bins none = {2'b00};
                bins r    = {2'b01};
                bins rw   = {2'b11};
                ignore_bins reserved = {2'b10};
            }
            PmpLock_cg: coverpoint sub_item.PmpCfg[0][7] iff(sub_item.rst);

            ValidM_cg: coverpoint sub_item.ValidM iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }
            MemReadM_cg: coverpoint sub_item.MemReadM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            StallW_cg: coverpoint sub_item.StallW iff(sub_item.rst)     { bins lo = {0}; bins hi = {1}; }

            TrapPendingM_cg: coverpoint sub_item.TrapPendingM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            FlushW_cg: coverpoint sub_item.FlushW iff(sub_item.rst)             { bins lo = {0}; bins hi = {1}; }

            CacheHitM_cg: coverpoint sub_item.CacheHitM iff(sub_item.rst)
            {
                bins miss = {0};
                bins hit  = {1};
            }

            MemWriteM_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            RegWriteM_cg: coverpoint sub_item.RegWriteM iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }
            FPURegWriteM_cg: coverpoint sub_item.FPURegWriteM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            FpLoadM_cg: coverpoint sub_item.FpLoadM iff(sub_item.rst) { bins lo = {0}; bins hi = {1}; }
            RegWriteW_cg: coverpoint sub_item.RegWriteW iff(sub_item.rst)       { bins lo = {0}; bins hi = {1}; }

            FpMemKind_cg: coverpoint FpMemKind iff(sub_item.rst && sub_item.ValidM && !sub_item.StallW && !sub_item.TrapPendingM && !sub_item.AmoM)
            {
                bins flw = {FPM_FLW};
                bins fld = {FPM_FLD};
                bins fsd = {FPM_FSD};
                ignore_bins none = {FPM_NONE};
            }
            FpMemGeom_cg: coverpoint {MisCls, FpWordOffset4} iff(sub_item.rst && sub_item.ValidM && !sub_item.StallW &&
                !sub_item.TrapPendingM && !sub_item.AmoM && (FpMemKind inside {FPM_FLD, FPM_FSD}))
            {
                bins aligned = {{K_ALIGNED, 1'b0}};
                bins word_offset4 = {{K_WORD, 1'b1}} with (FINAL_DATA_WIDTH == 64);
                bins word = {{K_WORD, 1'b0}};
                bins line = {{K_LINE, 1'b0}};
                bins page = {{K_PAGE, 1'b0}};
            }
            FpIoFault_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst && sub_item.ValidM && !sub_item.StallW && !sub_item.TrapPendingM &&
                                                           (FpMemKind inside {FPM_FLD, FPM_FSD}) && sub_item.DataExcM && sub_item.IoM &&
                                                           !(sub_item.DataExcCauseM inside {LoadPageFault, StorePageFault}))
            {
                bins fld = {0};
                bins fsd = {1};
            }

            SelectorM_cg: coverpoint sub_item.SelectorM iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            SelectorW_cg: coverpoint sub_item.SelectorW iff(sub_item.rst)
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            MoveOperationM_cg: coverpoint sub_item.MoveOperationM iff(sub_item.rst)
            {
                bins fpu_to_reg = {FPUToReg};
                bins reg_to_fpu = {RegToFPU};
                bins fpu_to_fpu = {FPUToFPU};
            }


            RdM_cg: coverpoint sub_item.RdM iff(sub_item.rst)
            {
                ignore_bins x0 = {zero};
            }

            ALUOutM_cg: coverpoint sub_item.ALUOutM[$bits(sub_item.ALUOutM)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            ReadDataW_cg: coverpoint sub_item.ReadDataW[$bits(sub_item.ReadDataW)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }
            ALUOutW_cg: coverpoint sub_item.ALUOutW[$bits(sub_item.ALUOutW)-1] iff(sub_item.rst)
            {
                bins negative = {1};
                bins positive = {0};
            }

            Mode_cg: coverpoint sub_item.SatpMode
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM)
            {
                bins bare = {Bare};
                bins sv32 = {Sv32} with (FINAL_DATA_WIDTH == 32);
                bins sv39 = {Sv39} with (FINAL_DATA_WIDTH == 64);
                bins sv48 = {Sv48} with (FINAL_DATA_WIDTH == 64);
                bins sv57 = {Sv57} with (FINAL_DATA_WIDTH == 64);
            }
            Priv_cg: coverpoint sub_item.DataMode
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM)
            {
                bins user       = {UserMode};
                bins supervisor = {SupervisorMode};
                bins machine    = {MachineMode};
            }
            Mode_x_Priv_cx: cross Mode_cg, Priv_cg;
            PmpData_cx: cross PmpType_cg, PmpPerm_cg, PmpLock_cg, Priv_cg, MemWriteM_cg;
            DataExc_cg: coverpoint sub_item.DataExcCauseM iff(sub_item.rst && !sub_item.StallW && sub_item.DataExcM)
            {
                bins load_access  = {LoadAccessFault};
                bins store_access = {StoreAccessFault};
                bins load_page    = {LoadPageFault};
                bins store_page   = {StorePageFault};
            }
            PTWBusy_cg: coverpoint sub_item.PTWBusy iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            ITLBWaitF_cg: coverpoint sub_item.ITLBWaitF iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            TLBFlush_cg: coverpoint sub_item.TLBFlush iff(sub_item.rst)
            {
                bins lo = {0};
                bins hi = {1};
            }
            FlushKind_cg: coverpoint {sub_item.TLBFlushAnyVA, sub_item.TLBFlushAnyAsid} iff(sub_item.rst && sub_item.TLBFlush)
            {
                bins all     = {2'b11};
                bins asid    = {2'b10};
                bins va      = {2'b01};
                bins va_asid = {2'b00};
            }
            IWalk_cg: coverpoint {sub_item.RefillI, sub_item.FaultI, sub_item.FaultAccI} iff(sub_item.rst)
            {
                bins none   = {3'b000};
                bins refill = {3'b100};
                bins pfault = {3'b010};
                bins afault = {3'b011};
            }
            RefillLevel_cg: coverpoint sub_item.RefillLevel iff(sub_item.rst && sub_item.RefillI)
            {
                bins lvl[] = {[0:MAX_LEVEL]};
            }
            RefillG_cg: coverpoint sub_item.RefillFlags[6] iff(sub_item.rst && sub_item.RefillI)
            {
                bins non_g = {0};
                bins g     = {1};
            }
            HitModeLevel_cg: coverpoint {sub_item.SatpMode, sub_item.HitLevel}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode && sub_item.SatpMode != Bare && sub_item.DTLBHit)
            {
                bins pair[] = ml_bins;
            }
            VaFault_cg: coverpoint {sub_item.SatpMode, sub_item.MemWriteM, sub_item.DTLBVAFault}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode)
            {
                bins pair[] = va_bins;
            }
            HitClass_cg: coverpoint sub_item.HitClass
                iff(sub_item.rst && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    sub_item.DataMode != MachineMode && sub_item.SatpMode != Bare)
            {
                bins g_other_asid  = {3'd1};
                bins g_same_asid   = {3'd2};
                bins asid_match    = {3'd3};
                bins asid_mismatch = {3'd4};
            }
            PtePmp_cg: coverpoint {sub_item.PmpCfg[0][4:3] == 2'b10, sub_item.PmpCfg[0][0], sub_item.PtePmpFault} iff(sub_item.rst && sub_item.PTWBusy)
            {
                bins pass          = {3'b000, 3'b010, 3'b100, 3'b110};
                bins region_deny   = {3'b001, 3'b011};
                bins na4_noperm    = {3'b101};
                bins na4_straddle  = {3'b111} with (FINAL_DATA_WIDTH == 64);
            }

            PtePmpType_cg: coverpoint {sub_item.PmpCfg[0][7], sub_item.PmpCfg[0][4:3], sub_item.PmpCfg[0][2:0], sub_item.PtePmpFault}
                iff(sub_item.rst && sub_item.PTWBusy)
            {
                bins tor_pass    = {7'b0_01_001_0};
                bins tor_deny    = {7'b0_01_000_1};
                bins tor_partial = {7'b0_01_011_1} with (FINAL_DATA_WIDTH == 64);
                bins napot_pass  = {7'b0_11_001_0};
                bins napot_deny  = {7'b0_11_000_1};
                bins xonly_deny  = {7'b0_11_100_1};
                bins lock_pass   = {7'b1_11_001_0};
                bins lock_deny   = {7'b1_11_000_1};
                bins no_match    = {7'b0_11_111_1};
            }

            IoKind_cg: coverpoint sub_item.MemWriteM iff(sub_item.rst && sub_item.UncachedM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins load  = {0};
                bins store = {1};
            }
            IoSize_cg: coverpoint load_store_t'(sub_item.funct3M) iff(sub_item.rst && sub_item.UncachedM && !sub_item.StallW && !sub_item.TrapPendingM)
            {
                bins b   = {B};
                bins hw  = {HW};
                bins w   = {W};
                bins bu  = {BU};
                bins hwu = {HWU};
                bins wu  = {WU} with (FINAL_DATA_WIDTH == 64);
                bins d   = {D}  with (FINAL_DATA_WIDTH == 64);
            }
            IoFreeze_cg: coverpoint sub_item.StallW iff(sub_item.rst && sub_item.UncachedM && sub_item.UcDone)
            {
                bins advance = {0};
                bins frozen  = {1};
            }
            MisAtomic_cg: coverpoint {sub_item.AmoOpM == AMO_LR, sub_item.AmoOpM == AMO_SC, sub_item.DataExcCauseM}
                iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM && sub_item.AmoM && (MisCls != K_ALIGNED) && sub_item.DataExcM)
            {
                bins lr_misaligned  = {{2'b10, LoadAddrMisaligned}};
                bins lr_access      = {{2'b10, LoadAccessFault}};
                bins sc_misaligned  = {{2'b01, StoreAddrMisaligned}};
                bins sc_access      = {{2'b01, StoreAccessFault}};
                bins rmw_misaligned = {{2'b00, StoreAddrMisaligned}};
                bins rmw_access     = {{2'b00, StoreAccessFault}};
            }
            IoAmoOp_cg: coverpoint sub_item.AmoOpM iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM && sub_item.AmoM && sub_item.IoM && sub_item.DataExcM)
            {
                bins lr  = {AMO_LR};
                bins sc  = {AMO_SC};
                bins rmw = {AMO_SWAP, AMO_ADD, AMO_XOR, AMO_AND, AMO_OR, AMO_MIN, AMO_MAX, AMO_MINU, AMO_MAXU};
            }
            IoAmoCause_cg: coverpoint sub_item.DataExcCauseM iff(sub_item.rst && !sub_item.StallW && !sub_item.TrapPendingM && sub_item.AmoM && sub_item.IoM && sub_item.DataExcM)
            {
                bins load_access  = {LoadAccessFault};
                bins store_access = {StoreAccessFault};
            }

            MisPart_cg: coverpoint sub_item.MisPart iff(sub_item.rst)
            {
                bins lo   = {MisLo};
                bins hi   = {MisHi};
                bins lo_wr = {MisLoWr};
            }
            MisAccess_cg: coverpoint MisCode
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    !sub_item.AmoM && !sub_item.DataExcM && (MisCls != K_ALIGNED))
            {
                bins mis[] = mis_bins;
            }
            MisFault_cg: coverpoint {sub_item.MemWriteM, sub_item.MisPart == MisHi, sub_item.DataExcCauseM inside {LoadPageFault, StorePageFault}}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    !sub_item.AmoM && sub_item.DataExcM && (MisCls inside {K_WORD, K_LINE, K_PAGE}))
            {
                bins load_lo_access  = {3'b000};
                bins load_lo_page    = {3'b001};
                bins load_hi_access  = {3'b010};
                bins load_hi_page    = {3'b011};
                bins store_lo_access = {3'b100};
                bins store_lo_page   = {3'b101};
                bins store_hi_access = {3'b110};
                bins store_hi_page   = {3'b111};
            }
            MisIo_cg: coverpoint {sub_item.MemWriteM, 3'(MisCls)}
                iff(sub_item.rst && !sub_item.StallW && sub_item.ValidM && (sub_item.MemReadM || sub_item.MemWriteM) && !sub_item.TrapPendingM &&
                    !sub_item.AmoM && sub_item.DataExcM && sub_item.IoM && !(sub_item.DataExcCauseM inside {LoadPageFault, StorePageFault}) &&
                    (MisCls != K_ALIGNED))
            {
                bins load_in_word  = {{1'b0, 3'(K_IN_WORD)}};
                bins load_word     = {{1'b0, 3'(K_WORD)}};
                bins load_line     = {{1'b0, 3'(K_LINE)}};
                bins load_page     = {{1'b0, 3'(K_PAGE)}};
                bins store_in_word = {{1'b1, 3'(K_IN_WORD)}};
                bins store_word    = {{1'b1, 3'(K_WORD)}};
                bins store_line    = {{1'b1, 3'(K_LINE)}};
                bins store_page    = {{1'b1, 3'(K_PAGE)}};
            }

            MemWrite_x_CacheHit_cx: cross MemWriteM_cg, CacheHitM_cg;
            Selector_x_RegWrite_cx: cross SelectorM_cg, RegWriteM_cg;
            MemRead_x_CacheHit_cx:  cross MemReadM_cg, CacheHitM_cg;
            FpLoadM_x_CacheHit_cx:  cross FpLoadM_cg, CacheHitM_cg;
            FpLoadM_x_Trap_cx:      cross FpLoadM_cg, TrapPendingM_cg;
            LoadLane_cx:  cross LoadSize_cg, Lane_cg;
            FpMem_x_Geom_cx: cross FpMemKind_cg, FpMemGeom_cg
            {
                ignore_bins flw_geom = binsof(FpMemKind_cg.flw);
            }
            IoAccess_cx: cross IoKind_cg, IoSize_cg
            {
                ignore_bins store_unsigned = binsof(IoKind_cg.store) && binsof(IoSize_cg) intersect {BU, HWU, WU};
            }
            IoAmo_cx: cross IoAmoOp_cg, IoAmoCause_cg
            {
                ignore_bins lr_store = binsof(IoAmoOp_cg.lr) && binsof(IoAmoCause_cg.store_access);
                ignore_bins lr_load  = !binsof(IoAmoOp_cg.lr) && binsof(IoAmoCause_cg.load_access);
            }
            StoreLane_cx: cross StoreSize_cg, Lane_cg;

        endgroup:cvr_grp

        // Adds one bin per page level that the mode has, where level 0 is the 4 KiB page.
        function void add_levels (vm_mode_t mode);
            for (int l = 0; l < vm_levels(mode); l++)
            begin
                ml_bins = new[ml_bins.size() + 1](ml_bins);
                ml_bins[ml_bins.size() - 1] = int'({mode, 3'(l)});
            end
        endfunction:add_levels

        // Adds the {mode, store, VAFault} bins, where VAFault exists only on RV64 in a translating mode.
        function void add_va (vm_mode_t mode, bit can_fault);
            for (int st = 0; st < 2; st++)
                for (int vf = 0; vf <= int'(can_fault); vf++)
                begin
                    va_bins = new[va_bins.size() + 1](va_bins);
                    va_bins[va_bins.size() - 1] = int'({mode, 1'(st), 1'(vf)});
                end
        endfunction:add_va

        // Adds coverage bins for each misaligned access size and offset within a word.
        function void add_mis ();
            for (int st = 0; st < 2; st++)
                for (int sz = 1; sz <= ((FINAL_DATA_WIDTH == 64) ? 3 : 2); sz++)
                    for (int off = 0; off < MIS_WORD_BYTES; off++)
                    begin
                        if ((off % (1 << sz)) == 0)
                            continue;
                        if (off + (1 << sz) <= MIS_WORD_BYTES)
                            add_mis_bin(st, sz, off, K_IN_WORD);
                        else
                        begin
                            add_mis_bin(st, sz, off, K_WORD);
                            add_mis_bin(st, sz, off, K_LINE);
                            add_mis_bin(st, sz, off, K_PAGE);
                        end
                    end
        endfunction:add_mis

        // Appends the encoded misaligned-access bin for one store, size, offset and class.
        function void add_mis_bin (int st, int sz, int off, mis_kind_t cls);
            mis_bins = new[mis_bins.size() + 1](mis_bins);
            mis_bins[mis_bins.size() - 1] = int'({1'(st), 2'(sz), 3'(off), 3'(cls)});
        endfunction:add_mis_bin

        // Constructs the subscriber, builds its bins, and creates the covergroup.
        function new (string name = "mem_subscriber", uvm_component parent = null);
            super.new(name,parent);
            add_mis();
            add_va(Bare, 0);
            if (FINAL_DATA_WIDTH == 64)
            begin
                add_levels(Sv39);
                add_levels(Sv48);
                add_levels(Sv57);
                add_va(Sv39, 1);
                add_va(Sv48, 1);
                add_va(Sv57, 1);
            end
            else
            begin
                add_levels(Sv32);
                add_va(Sv32, 0);
            end
            cvr_grp = new();
        endfunction

        // Stores the received item, derives its misalignment and FP kinds, and samples the covergroup.
        virtual function void write (T t);
            sub_item = t;
            MisCls   = mis_kind($unsigned(t.ALUOutM), 1 << t.funct3M[1:0]);
            FpWordOffset4 = FINAL_DATA_WIDTH == 64 && MisCls == K_WORD && t.ALUOutM[2:0] == 3'd4;
            MisCode  = int'({t.MemWriteM, t.funct3M[1:0], 3'(t.ALUOutM[MIS_BYTE_OFF_W-1:0]), 3'(MisCls)});
            FpMemKind = FPM_NONE;
            if(t.FpLoadM && (load_store_t'(t.funct3M) == W))
                FpMemKind = FPM_FLW;
            else if(t.FpLoadM && (load_store_t'(t.funct3M) == D))
                FpMemKind = FPM_FLD;
            else if(t.MemWriteM && (load_store_t'(t.funct3M) == D))
                FpMemKind = FPM_FSD;
            if(!t.rst)
                AxiSeen = '0;
            else
                AxiSeen |= {t.AxiReq[1] === 1'b1, (t.AxiReq[0] === 1'b1) && !t.PTWBusy};
            ResetState = '0;
            if(!t.rst && PrevRst)
                ResetState = PrevBusy;
            cvr_grp.sample();
            PrevRst  = t.rst;
            PrevBusy = t.Busy;
            if(!t.StallW)
                AxiSeen = '0;
        endfunction

    endclass:mem_subscriber

endpackage: mem_subscriber_pkg
