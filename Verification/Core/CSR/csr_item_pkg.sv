// =============================================================================
// csr_item_pkg.sv
// -----------------------------------------------------------------------------
// CSR sequence item package for UVM verification.
//
// Stimulus covers every implemented CSR, a few unknown addresses (illegal),
// all six CSR operations, synchronous exceptions, MRET, WFI and the interrupt
// lines, with Commit (the M instruction advances) mostly high. MTime is a
// new random 64-bit value every cycle. MRET with the reset MPP (U) enters
// U-mode; any trap returns to M, so both modes are exercised.
// =============================================================================
package csr_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    class csr_item extends uvm_sequence_item;

        `uvm_object_utils(csr_item)

        function new (string name = "csr_item");
            super.new(name);
        endfunction: new

        rand logic                        rst;
        rand csr_t                         CsrOperation;
        rand gpr_t                         Rs;
        rand logic                         ExcValid;
        rand logic [4:0]                   ExcCause;   // Raw stimulus includes the legacy cause-10 test
        rand logic                         mret;
        rand logic                         sret;
        rand logic [FINAL_DATA_WIDTH-1:0]  PC;
        rand logic [FINAL_DATA_WIDTH-1:0]  Address;
        rand logic                         CsrAccess;
        rand logic [FINAL_DATA_WIDTH-1:0]  CsrIn;
        rand logic                         Commit;
        rand logic                         Wfi;
        rand logic                         SfenceVma;
        rand logic [MMU_ASID_W-1:0]        SfenceAsid;   // SFENCE.VMA rs2 value (ASID bits)
        rand logic                         FpRegWrite;    // the M instruction writes an FPR (FLW, FP result)
        rand logic [4:0]                   FpFlagsRaw;    // flags the M instruction raised, fflags bit order
        fflags_t                           FpFlags;       // FpFlagsRaw as the port type (post_randomize)
        rand logic [63:0]                  MTime;
        rand logic                         TimerInterrupt;
        rand logic                         ExternalInterrupt;
        rand logic                         SoftwareInterrupt;
        rand logic                         SExternalInterrupt;
        rand csr_index_t                   CsrIndex;
        logic [FINAL_DATA_WIDTH-1:0]       CsrOutPC;
        logic [FINAL_DATA_WIDTH-1:0]       CsrOut;
        logic                              TrapIsSet;
        logic                              TrapTaken;
        logic                              InterruptPending;
        round_mode_t                       RoundingMode;
        priv_mode_t                        PrivMode;
        priv_mode_t                        DataMode;
        logic                              WfiStall;
        logic                              FsOff;
        vm_mode_t                          SatpMode;
        logic [MMU_ASID_W-1:0]             SatpAsid;
        logic [MMU_PPN_W-1:0]              SatpPpn;
        logic                              MStatusSUM, MStatusMXR, TLBFlush, TLBFlushAnyVA, TLBFlushAnyAsid;

        bit chk_csrout = 1;     // CsrOut is predictable (not a cycle-counter read)

        constraint LowResetProb { rst dist {0:=5,1:=400}; }
        constraint CommitProb   { Commit dist {0:=15,1:=85}; }
        constraint ValidCsrOperation
        {
            if(CsrAccess)
                CsrOperation inside {csrrw,csrrs,csrrc,csrrwi,csrrsi,csrrci};
        }
        // One instruction is either a CSR access, an MRET, an SRET, a WFI, an SFENCE.VMA
        // or an FP instruction (FPR write and/or flags; it may also trap, which commits neither)
        constraint DirectedTraffic
        {
            ExcValid dist {0 := 80, 1 := 20};
            ExcCause inside {[0:11], InstrPageFault, LoadPageFault, StorePageFault};
            $countones({CsrAccess, mret, sret, Wfi, SfenceVma}) <= 1;
            ExcValid -> !(CsrAccess || mret || sret || Wfi || SfenceVma);
            (FpRegWrite || (FpFlagsRaw != 5'b0)) -> !(CsrAccess || mret || sret || Wfi || SfenceVma);
            mret dist {0:=92, 1:=8};
            sret dist {0:=94, 1:=6};
            Wfi dist {0:=95, 1:=5};
            SfenceVma dist {0:=94, 1:=6};
            FpRegWrite dist {0:=94, 1:=6};
            FpFlagsRaw dist {5'b0 := 94, [5'b00001:5'b11111] :/ 6};
            CsrAccess dist {0:=40, 1:=60};
        }
        constraint CsrSelection
        {
            CsrIndex dist {
                [fflags:fcsr] :/ 6, mstatus := 8, misa := 2, medeleg := 3, mideleg := 3, mie := 6, mtvec := 6,
                mscratch := 6, mepc := 6, mcause := 6, mtval := 6, mip := 3, mstatush := 1, mcycle := 2,
                minstret := 4, mcycleh := 1, minstreth := 3, cycle := 2, instret := 3, cycleh := 1, instreth := 1,
                mcounteren := 6, menvcfg := 2, menvcfgh := 1, time_csr := 3, timeh_csr := 2,
                mvendorid := 1, marchid := 1, mimpid := 1, mhartid := 1,
                tselect := 1, tdata1 := 1, tdata2 := 1, tdata3 := 1, tinfo := 1,
                stimecmp := 5, stimecmph := 4, sstatus := 6, sie := 4, stvec := 4, scounteren := 4, senvcfg := 2, sscratch := 4,
                sepc := 4, scause := 4, stval := 4, sip := 4, satp := 3, medelegh := 1, pmpcfg0 := 3, pmpaddr0 := 3
            };
        }
        // MTime and the stimecmp write value (B7 Sstc): common edge values so that time lands below, on and above
        // stimecmp, in the high word and across the RV32 halves, as well as anywhere in the 64-bit range
        constraint MTimeEdges
        {
            MTime dist {64'h0 := 2, 64'h1 := 2, 64'h0000_0000_FFFF_FFFF := 2, 64'h0000_0001_0000_0000 := 2,
                        64'hFFFF_FFFF_FFFF_FFFF := 2, [64'h0:64'hFFFF_FFFF_FFFF_FFFF] :/ 10};
        }
        constraint StimecmpWrite
        {
            if(CsrAccess && CsrIndex inside {stimecmp, stimecmph})
                CsrIn dist {'0 := 2, FINAL_DATA_WIDTH'(1) := 2, FINAL_DATA_WIDTH'(32'hFFFF_FFFF) := 2, '1 := 2,
                            [0:{FINAL_DATA_WIDTH{1'b1}}] :/ 8};
        }
        // A rand enum only takes its named values, so CSR numbers csr_index_t
        // does not name (mhpm*, mcountinhibit, unknown, S/H-level) are drawn
        // as raw numbers and cast in post_randomize.
        rand bit          raw_csr;
        rand logic [11:0] raw_index;
        constraint RawCsr
        {
            raw_csr dist {0:=88, 1:=12};
            raw_index dist {
                12'hB03 := 2, 12'hB1F := 2, 12'h323 := 2, 12'h320 := 2,
                12'h7C0 := 2, 12'h5A8 := 2, 12'h10B := 2, 12'h200 := 2,
                [12'h3A0:12'h3A3] :/ 4, [12'h3B0:12'h3BF] :/ 8,
                12'h3A4 := 1, 12'h3AE := 1, 12'h3C0 := 1, 12'h3EF := 1, 12'h747 := 1, 12'h757 := 1
            };
        }
        function void post_randomize();
            if(raw_csr)
                CsrIndex = csr_index_t'(raw_index);
            FpFlags = fflags_t'(FpFlagsRaw);
            post_randomize_sfence();
        endfunction
        constraint InterruptDistribution
        {
            TimerInterrupt dist {0:=8,1:=1};
            ExternalInterrupt dist {0:=8,1:=1};
            SoftwareInterrupt dist {0:=8,1:=1};
            SExternalInterrupt dist {0:=8,1:=1};
        }
        // With IALIGN = 16 only bit 0 of an instruction address is always zero
        // (Priv §3.1.14); bit 1 is meaningful and may be written to mepc/sepc.
        constraint Alignment { PC[0] == 1'b0; }
        // satp write value (B5.4): every legal MODE, unsupported MODEs and the all-ones / zero ASID all
        // occur, and the MODE repeats often enough for the same-MODE write (no flush) to be hit
        constraint SatpWrite
        {
            if(CsrAccess && CsrIndex == satp)
            {
                if(FINAL_DATA_WIDTH == 64)
                {
                    CsrIn[63:60] dist {4'd0 := 12, 4'd8 := 12, 4'd9 := 12, 4'd10 := 12, [4'd1:4'd7] :/ 6, [4'd11:4'd15] :/ 6};
                    CsrIn[59:44] dist {16'h0000 := 2, 16'hFFFF := 2, [16'h0001:16'hFFFE] :/ 1};
                }
                else
                {
                    CsrIn[31] dist {1'b0 := 1, 1'b1 := 1};
                    CsrIn[30:22] dist {9'h000 := 2, 9'h1FF := 2, [9'h001:9'h1FE] :/ 1};
                }
            }
        }
        // SFENCE.VMA operands: rs1 value zero (all addresses) and rs2 ASID bits zero (all ASIDs) both occur.
        // CsrIn is otherwise free here because an instruction is either a CSR access or an SFENCE.VMA.
        rand bit SfenceZeroVa, SfenceZeroAsid;
        function void post_randomize_sfence();
            if(SfenceVma && SfenceZeroVa)
                CsrIn = '0;
            if(SfenceVma && SfenceZeroAsid)
                SfenceAsid = '0;
        endfunction

        virtual function string convert2str();
            return $sformatf("\tInputs: rst = %0d | Commit = %0d | CsrOp = %s | Rs = %s | ExcValid = %0d | ExcCause = %0d | mret = %0d | PC = %0h | Addr = %0h | CsrAccess = %0d | CsrIn = %0h | Wfi = %0d | MTime = %0h | TI = %0d | EI = %0d | SI = %0d | CsrIdx = %s
            Outputs: CsrOutPC = %0h | CsrOut = %0h | TrapIsSet = %0d | TrapTaken = %0d | InterruptPending = %0d | RoundingMode = %s | PrivMode = %s | WfiStall = %0d | FsOff = %0d",
            rst,Commit,CsrOperation.name(),Rs.name(),ExcValid,ExcCause,mret,PC,Address,CsrAccess,CsrIn,Wfi,MTime,TimerInterrupt,ExternalInterrupt,SoftwareInterrupt,CsrIndex.name(),
            CsrOutPC,CsrOut,TrapIsSet,TrapTaken,InterruptPending,RoundingMode.name(),PrivMode.name(),WfiStall,FsOff);
        endfunction: convert2str

        function bit chk(string name, logic [63:0] act, logic [63:0] exp);
            if(act !== exp)
            begin
                `uvm_info({name, " Mismatch"}, $sformatf("Expected: %0h Actual: %0h", exp, act), UVM_LOW)
                return 1'b0;
            end
            return 1'b1;
        endfunction:chk

        // this = actual, rhs = expected
        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            csr_item e;
            bit ok;
            if(!$cast(e, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a csr_item")
                return 1'b0;
            end
            ok = super.do_compare(rhs, comparer);
            ok &= chk("TrapIsSet", TrapIsSet, e.TrapIsSet) & chk("TrapTaken", TrapTaken, e.TrapTaken);
            ok &= chk("InterruptPending", InterruptPending, e.InterruptPending);
            ok &= chk("RoundingMode", RoundingMode, e.RoundingMode);
            ok &= chk("PrivMode", PrivMode, e.PrivMode) & chk("WfiStall", WfiStall, e.WfiStall);
            ok &= chk("FsOff", FsOff, e.FsOff);                 // mstatus.FS = Off (Priv §3.1.6.7)
            ok &= chk("DataMode", DataMode, e.DataMode);
            ok &= chk("TLBFlush", TLBFlush, e.TLBFlush);
            ok &= chk("TLBFlushAnyVA", TLBFlushAnyVA, e.TLBFlushAnyVA) & chk("TLBFlushAnyAsid", TLBFlushAnyAsid, e.TLBFlushAnyAsid);
            ok &= chk("SatpMode", SatpMode, e.SatpMode) & chk("SatpAsid", SatpAsid, e.SatpAsid) & chk("SatpPpn", SatpPpn, e.SatpPpn);
            ok &= chk("MStatusSUM", MStatusSUM, e.MStatusSUM) & chk("MStatusMXR", MStatusMXR, e.MStatusMXR);
            if(e.TrapIsSet)
                ok &= chk("CsrOutPC", CsrOutPC, e.CsrOutPC);
            if(e.chk_csrout)
                ok &= chk("CsrOut", CsrOut, e.CsrOut);
            return ok;
        endfunction:do_compare

        virtual function void do_copy (uvm_object rhs);
            csr_item o;
            if(!$cast(o, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a csr_item")
                return;
            end
            super.do_copy(rhs);
            copy_inputs(rhs);
            this.CsrOutPC = o.CsrOutPC;
            this.CsrOut = o.CsrOut;
            this.TrapIsSet = o.TrapIsSet;
            this.TrapTaken = o.TrapTaken;
            this.InterruptPending = o.InterruptPending;
            this.RoundingMode = o.RoundingMode;
            this.PrivMode = o.PrivMode;
            this.DataMode = o.DataMode;
            this.WfiStall = o.WfiStall;
            this.FsOff = o.FsOff;
            this.TLBFlush = o.TLBFlush;
            this.TLBFlushAnyVA = o.TLBFlushAnyVA;
            this.TLBFlushAnyAsid = o.TLBFlushAnyAsid;
            this.SatpMode = o.SatpMode;
            this.SatpAsid = o.SatpAsid;
            this.SatpPpn = o.SatpPpn;
            this.MStatusSUM = o.MStatusSUM;
            this.MStatusMXR = o.MStatusMXR;
            this.chk_csrout = o.chk_csrout;
        endfunction:do_copy

        virtual function void copy_inputs (uvm_object rhs);
            csr_item o;
            if(!$cast(o, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a csr_item")
                return;
            end
            this.rst = o.rst;
            this.CsrOperation = o.CsrOperation;
            this.Rs = o.Rs;
            this.ExcValid = o.ExcValid;
            this.ExcCause = o.ExcCause;
            this.mret = o.mret;
            this.sret = o.sret;
            this.PC = o.PC;
            this.Address = o.Address;
            this.CsrAccess = o.CsrAccess;
            this.CsrIn = o.CsrIn;
            this.Commit = o.Commit;
            this.Wfi = o.Wfi;
            this.SfenceVma = o.SfenceVma;
            this.SfenceAsid = o.SfenceAsid;
            this.FpRegWrite = o.FpRegWrite;
            this.FpFlagsRaw = o.FpFlagsRaw;
            this.FpFlags = o.FpFlags;
            this.MTime = o.MTime;
            this.TimerInterrupt = o.TimerInterrupt;
            this.ExternalInterrupt = o.ExternalInterrupt;
            this.SoftwareInterrupt = o.SoftwareInterrupt;
            this.SExternalInterrupt = o.SExternalInterrupt;
            this.CsrIndex = o.CsrIndex;
        endfunction:copy_inputs

    endclass: csr_item

endpackage:csr_item_pkg
