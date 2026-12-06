// =============================================================================
// mem_item_pkg.sv
// -----------------------------------------------------------------------------
// Memory stage sequence item package for UVM verification.
// =============================================================================
package mem_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Page tables of mem_test: one table page per level, the leaf table (level 0) last, in
    // the top of RAM below the I/O window, which no store reaches. RV32: Sv32 root (level 1) + leaf table. RV64: levels
    // 4..0, so the root of Sv57 / Sv48 / Sv39 is the table of level 4 / 3 / 2 and entry 0 of every
    // table points one level down: a VA whose upper segments are 0 gets the same walk in every mode.
    localparam int TABLE_LEVELS = (FINAL_DATA_WIDTH == 64) ? 5 : 2;
    // The top 4 KiB of RAM is the I/O window of mem_top (PMA): uncached, no AMO / LR / SC, not a
    // place for page tables (PTE reads from I/O fault), so the tables sit one page below it.
    localparam int IO_PAGES = 1;
    localparam logic [63:0] IO_LIMIT = 64'd1 << FINAL_ADDR_WIDTH;
    localparam logic [63:0] IO_BASE  = IO_LIMIT - 64'(IO_PAGES * 4096);
    localparam logic [33:0] TABLE_PA = (34'd1 << FINAL_ADDR_WIDTH) - 34'((TABLE_LEVELS + IO_PAGES) * 4096);
    localparam int PTE_BYTES = FINAL_DATA_WIDTH / 8;
    localparam int CASES = (FINAL_DATA_WIDTH == 64) ? 10 : 7;      // special entries 1..CASES of a table (mem_test)

    // Misaligned access geometry (Unpriv §2.6): a load / store is natural, misaligned inside one cache word, or crosses
    // a cache word, a cache line or a 4 KiB page (a page crossing is the last word of a page: also a word and line crossing)
    typedef enum {K_ALIGNED, K_IN_WORD, K_WORD, K_LINE, K_PAGE} mis_kind_t;
    localparam int MIS_WORD_BYTES = FINAL_DATA_WIDTH / 8;
    localparam int MIS_LINE_BYTES = CACHE_LINE_WORDS * MIS_WORD_BYTES;
    localparam int MIS_PAGE_BYTES = 4096;
    localparam int MIS_BYTE_OFF_W = $clog2(MIS_WORD_BYTES);
    localparam int MIS_LINE_OFF_W = $clog2(MIS_LINE_BYTES);

    // Class of an access of size bytes at va, from the address alone
    function automatic mis_kind_t mis_kind (logic [63:0] va, int size);
        int word_off, line_off, page_off;
        word_off = int'(va % MIS_WORD_BYTES);
        line_off = int'(va % MIS_LINE_BYTES);
        page_off = int'(va % MIS_PAGE_BYTES);
        if ((va % size) == 0)
            return K_ALIGNED;
        if (word_off + size <= MIS_WORD_BYTES)
            return K_IN_WORD;
        if (page_off + size > MIS_PAGE_BYTES)
            return K_PAGE;
        if (line_off + size > MIS_LINE_BYTES)
            return K_LINE;
        return K_WORD;
    endfunction:mis_kind

    // Physical page number of the table of a level (0 = leaf table)
    function automatic logic [MMU_PPN_W-1:0] table_ppn (int level);
        return MMU_PPN_W'((TABLE_PA >> 12) + 34'(TABLE_LEVELS - 1 - level));
    endfunction:table_ppn

    class mem_item extends uvm_sequence_item;
        
        `uvm_object_utils(mem_item)

        function new (string name = "mem_item");
            super.new(name);
        endfunction: new

        rand logic rst;
        rand priv_mode_t DataMode;
        rand logic [7:0] PmpCfg [PMP_ENTRIES];
        rand logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
        rand logic ValidM;
        rand logic TrapPendingM;
        rand logic MemReadM;
        rand bit [1:0] addr_region;      // 0: low 4 KiB, 1: rest of RAM, 2: outside RAM
        // Set by mem_berr_test: its flat predictor cannot know which uncached store gets an error response
        static bit no_io_window = 0;
        // Cleared by risc_top: its DUT runs at BENCH_MAP, which has no I/O window
        static bit dut_has_io = 1;
        rand bit IoWindow;               // untranslated access into the I/O window (uncached; AMO / LR / SC fault)
        rand mis_kind_t MisKind;         // alignment class of a load / store address
        rand bit HiEdge;                 // K_PAGE: starts on the page before a page whose entry faults (fault on the high part)
        rand logic signed [FINAL_DATA_WIDTH-1:0] ALUOutM;
        rand logic signed [FINAL_DATA_WIDTH-1:0] WriteDataM;
        rand logic [FINAL_DATA_WIDTH-1:0] PCPlus4M;
        rand gpr_t RdM;
        rand logic [2:0] funct3M;
        rand logic RegWriteM;
        rand logic [FINAL_DATA_WIDTH-1:0] CsrOutM;
        rand selector_t SelectorM;
        rand logic MemWriteM;
        rand fpr_t RdFM;
        rand logic [FINAL_FLP_WIDTH-1:0] FPUOutM;
        rand move_operation_t MoveOperationM;
        rand logic FPURegWriteM;
        rand logic FpLoadM;              // FLW: the loaded word is the FPR result
        rand logic AmoM;                 // A extension instruction
        rand amo_op_t AmoOpM;            // its operation
        rand bit reuse_lr_addr;          // SC targets the last LR address
        rand logic MStatusSUM;
        rand logic MStatusMXR;
        rand logic TLBFlush;             // SFENCE.VMA / satp write committed before this instruction
        rand bit [9:0] CaseIdx;          // entry of the table of level TgtLevel hit by a translated access (mem_test tables)
        rand bit [2:0] TgtLevel;         // level whose table holds CaseIdx; the segments above it are 0, those below pick page 0..31
        rand bit NonCanon;               // RV64: translated VA with bits 63:va_bits-1 not all equal
        rand vm_mode_t SatpMode;
        rand logic [MMU_ASID_W-1:0] SatpAsid;
        logic [MMU_PPN_W-1:0] SatpPpn;   // root table of the mode (driven by the interface)
        rand logic TLBFlushAnyVA;
        rand logic TLBFlushAnyAsid;
        rand logic [MMU_VPN_W-1:0] TLBFlushVPN;
        rand logic [MMU_ASID_W-1:0] TLBFlushAsid;
        rand bit Na4Pmp;                 // PMP entry 0 = NA4 over one PTE word (a 4 B read fits, an 8 B read straddles)
        rand bit [2:0] NaLevel;
        rand bit [4:0] NaEntry;
        static logic signed [FINAL_DATA_WIDTH-1:0] last_lr_addr = '0;

        // Cache hit response (DUT output). 0 = cache miss, pipeline stalls and
        // the *M inputs are held until the refill completes (CacheHitM == 1).
        logic CacheHitM;
        logic DataExcM;                  // PMP or RAM access fault (output of the memory stage)
        exc_cause_t DataExcCauseM;
        logic [FINAL_DATA_WIDTH-1:0] DataTvalM;   // faulting address of the part that faulted (Priv §3.1.16)
        mis_state_t MisPart;             // part of a crossing access in MEM (tied by mem_top / memory_wr, as DTLBHit)
        logic StallW;
        logic FlushW;
        logic FenceIM;

        // ITLB side of the walker: request (driven by the mem_top ITLB stand-in) and answer
        logic ITLBMissF;
        logic [FINAL_DATA_WIDTH-1:0] VAddrI;
        logic FaultClearI;
        logic PTWBusy;
        // Coverage view of the DTLB / walker (tied by mem_top, never compared)
        logic DTLBHit;
        logic DTLBVAFault;
        logic PtePmpFault;               // PTE read denied by PMP
        logic IoM, UncachedM, UcDone;    // M access in I/O; goes to the uncached port; port Done
        logic [2:0] HitLevel;
        logic [2:0] HitClass;            // 0 none, 1 G page other ASID, 2 G page same ASID, 3 ASID match, 4 VPN only (ASID miss)
        logic ITLBWaitF;
        logic RefillI;
        logic [MMU_VPN_W-1:0] RefillVPN;
        logic [MMU_PPN_W-1:0] RefillPPN;
        logic [2:0] RefillLevel;
        logic [6:0] RefillFlags;         // {G, D, A, U, X, W, R}
        logic [MMU_ASID_W-1:0] RefillAsid;
        logic FaultI;
        logic FaultAccI;

        logic ValidW;
        logic signed [FINAL_DATA_WIDTH-1:0] ReadDataW;
        gpr_t RdW;
        logic RegWriteW;
        selector_t SelectorW;
        logic [FINAL_DATA_WIDTH-1:0] PCPlus4W;
        logic [FINAL_DATA_WIDTH-1:0] CsrOutW;
        logic signed [FINAL_DATA_WIDTH-1:0] ALUOutW;
        fpr_t RdFW;
        logic [FINAL_FLP_WIDTH-1:0] FPUOutW;
        move_operation_t MoveOperationW;
        logic FPURegWriteW;

        // Compare mask set by the predictor: ReadDataW is only architectural
        // for a load (for any other instruction it is a don't-care).
        bit chk_readdata = 1;
        // FPUOutW of an FLW is the loaded word, defined only when the load is (no trap, no fault)
        bit chk_fpuout = 1;
        // A crossing access that leaves MEM without a fault has run all its parts: LastPart is the one it leaves from
        bit chk_part = 0;
        mis_state_t LastPart;


        // Entry 0 covers all of memory; Na4Pmp instead puts a 4-byte NA4 region (no permission, R, or R + W) on one
        // PTE word and RWX over everything in entry 1: an 8-byte PTE read there is a partial match
        constraint PmpProfile
        {
            Na4Pmp dist {0:=7, 1:=3};
            NaLevel < TABLE_LEVELS;
            NaEntry dist {0:=6, [1:31]:/4};
            foreach (PmpCfg[i])
                if (i == 0)
                    PmpCfg[i] inside {8'h18, 8'h19, 8'h1b, 8'h1c, 8'h1f, 8'h98, 8'h9f, 8'h10, 8'h11, 8'h13};
                else if (i == 1)
                    PmpCfg[i] == (Na4Pmp ? 8'h1f : 8'h00);
                else
                    PmpCfg[i] == 0;
            Na4Pmp  -> (PmpCfg[0] inside {8'h10, 8'h11, 8'h13});
            !Na4Pmp -> !(PmpCfg[0] inside {8'h10, 8'h11, 8'h13});
            foreach (PmpAddr[i])
                if (i == 0)
                    PmpAddr[i] == (Na4Pmp ? PMP_ADDR_W'((TABLE_PA + 34'(NaLevel) * 34'd4096 + 34'(NaEntry) * 34'(PTE_BYTES)) >> 2) : '1);
                else
                    PmpAddr[i] == (((i == 1) && Na4Pmp) ? '1 : '0);
        }

        //Insert random resets at random times
        constraint LowResetProb 
        {
            rst dist {0:=5,1:=200};
        }

        // Most accesses stay in the low 4 KiB so the small cache still hits; the rest of RAM and
        // addresses outside it (access faults) are drawn too.
        // A translated access walks the tables of mem_test: the segments of VA above level TgtLevel
        // are 0 (entry 0 of each table points down), segment TgtLevel is CaseIdx, the segments
        // between TgtLevel and 0 are 0, segment 0 and the same regions as above pick the page.
        // NonCanon (RV64): the top bit differs from bit va_bits-1: a page fault, no walk.
        constraint AddrRegion
        {
            addr_region dist {0:=70, 1:=20, 2:=10};
            (addr_region == 0) && !(SatpMode != Bare && DataMode != MachineMode) -> ((ALUOutM >> 12) == 0);
            (addr_region == 1) && !(SatpMode != Bare && DataMode != MachineMode) -> (((ALUOutM >> 12) != 0) && ((ALUOutM >> FINAL_ADDR_WIDTH) == 0));
            (addr_region == 2) && !(SatpMode != Bare && DataMode != MachineMode) -> ((ALUOutM >> FINAL_ADDR_WIDTH) != 0);
            (SatpMode != Bare && DataMode != MachineMode && !NonCanon) ->
            {
                TgtLevel >= 1;
                (SatpMode == Sv32) -> (TgtLevel <= 1);
                (SatpMode == Sv39) -> (TgtLevel <= 2);
                (SatpMode == Sv48) -> (TgtLevel <= 3);
                (SatpMode == Sv57) -> (TgtLevel <= 4);
                CaseIdx < (1 << MMU_IDX_W);
                ((ALUOutM >> (12 + (TgtLevel + 1) * MMU_IDX_W)) == 0);
                (((ALUOutM >> (12 + TgtLevel * MMU_IDX_W)) & ((FINAL_DATA_WIDTH'(1) << MMU_IDX_W) - 1)) == FINAL_DATA_WIDTH'(CaseIdx));
                (((ALUOutM >> (12 + MMU_IDX_W)) & ((FINAL_DATA_WIDTH'(1) << ((TgtLevel - 1) * MMU_IDX_W)) - 1)) == 0);
                (addr_region == 0) -> (ALUOutM[12 +: MMU_IDX_W] == 0);
                (addr_region == 1) -> (ALUOutM[12 +: MMU_IDX_W] inside {[1:31]});
                (addr_region == 2) -> (ALUOutM[12 +: MMU_IDX_W] >= 32);
            }
            (FINAL_DATA_WIDTH == 32) -> !NonCanon;
            NonCanon dist {0:=9, 1:=1};
            (NonCanon && SatpMode == Sv39) -> (ALUOutM[FINAL_DATA_WIDTH-1] != ((ALUOutM >> 38) & 1));
            (NonCanon && SatpMode == Sv48) -> (ALUOutM[FINAL_DATA_WIDTH-1] != ((ALUOutM >> 47) & 1));
            (NonCanon && SatpMode == Sv57) -> (ALUOutM[FINAL_DATA_WIDTH-1] != ((ALUOutM >> 56) & 1));
        }

        // Sv32 on RV32; Sv39 / Sv48 / Sv57 on RV64 (Bare is common enough to keep its checks). The page tables
        // never change (stores skip the table pages), so a TLB entry never goes stale; the mode,
        // SatpPpn and ASID may change with any item, a PMP change comes with a full flush (the driver).
        // Flushes happen between memory instructions (they commit from a CSR / SFENCE.VMA).
        constraint Mmu
        {
            if (FINAL_DATA_WIDTH == 32)
                SatpMode dist {Sv32:=3, Bare:=1};
            else
                SatpMode dist {Sv39:=2, Sv48:=2, Sv57:=2, Bare:=1};
            SatpAsid      inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            TLBFlushAsid  inside {0, 1, 2, {MMU_ASID_W{1'b1}}};
            TLBFlushAnyVA   dist {0:=1, 1:=1};
            TLBFlushAnyAsid dist {0:=1, 1:=1};
            TLBFlushVPN inside {[0:31]};
            TLBFlush dist {0:=95, 1:=5};
            TLBFlush -> (!MemReadM && !MemWriteM);
            CaseIdx dist {0:=60, [1:CASES]:/35, [CASES+1:(1 << MMU_IDX_W)-1]:/5};
            (MemWriteM && !IoWindow) -> !(ALUOutM[12 +: MMU_IDX_W] inside {[TABLE_PA[16:12]:31]});
        }

        // I/O window: a bare or machine-mode address inside [IO_BASE, IO_LIMIT) (any size, load / store / atomic)
        constraint IoWindowAddr
        {
            no_io_window -> (IoWindow == 0);
            IoWindow dist {0:=8, 1:=2};
            IoWindow -> (!(SatpMode != Bare && DataMode != MachineMode) && (addr_region == 1) &&
                         ($unsigned(ALUOutM) >= IO_BASE) && ($unsigned(ALUOutM) < IO_LIMIT));
        }

        constraint TrapPendingProb { TrapPendingM dist {0:=95, 1:=5}; }

        //Register destination cannot be zero in write
        constraint WriteRegNotZero
        {
            RegWriteM == 1 -> RdM != zero;
        }

        // A bubble has no side effects; only an AMO* both reads and writes.
        constraint BubbleIsInert
        {
            !ValidM -> (!MemReadM && !MemWriteM && !RegWriteM && !FPURegWriteM && !AmoM);
            (MemReadM && MemWriteM) -> AmoM;
        }

        // FLW as decode emits it: a valid word load that writes an FPR (no GPR), through the load path
        constraint FpLoadShape
        {
            FpLoadM dist {0:=90, 1:=10};
            FpLoadM -> (ValidM && MemReadM && !MemWriteM && !AmoM && FPURegWriteM && !RegWriteM &&
                        (SelectorM == MemToReg) && (load_store_t'(funct3M) == W));
        }

        // Atomics as decode emits them: result through the load path, LR only
        // reads, SC only writes, AMO* read and write; .W, and .D on RV64.
        // An SC mostly targets the last LR address so it can succeed.
        constraint AtomicShape
        {
            AmoM dist {0:=80, 1:=20};
            !AmoM -> (AmoOpM == AMO_ADD);
            AmoM -> (ValidM && RegWriteM && !FPURegWriteM && (SelectorM == MemToReg));
            AmoM -> (MemReadM == (AmoOpM != AMO_SC)) && (MemWriteM == (AmoOpM != AMO_LR));
            AmoM -> (load_store_t'(funct3M) inside {W, D});
            AmoOpM dist {AMO_LR := 25, AMO_SC := 25, [AMO_ADD:AMO_SWAP] := 10, AMO_XOR := 5, AMO_OR := 5,
                         AMO_AND := 5, AMO_MIN := 5, AMO_MAX := 5, AMO_MINU := 5, AMO_MAXU := 5};
            reuse_lr_addr dist {0:=1, 1:=3};
            reuse_lr_addr -> ((load_store_t'(funct3M) == W) || (last_lr_addr[2:0] == 3'b000));
            (AmoM && (AmoOpM == AMO_SC) && reuse_lr_addr) -> (ALUOutM == last_lr_addr);
        }

        function void post_randomize();
            if(AmoM && !TrapPendingM && (AmoOpM == AMO_LR))
                last_lr_addr = ALUOutM;
        endfunction:post_randomize

        // Legal access sizes for the XLEN (LWU/LD/SD are RV64 only).
        constraint LegalAccess
        {
            if(FINAL_DATA_WIDTH == 64)
            {
                MemReadM  -> load_store_t'(funct3M) inside {B, HW, W, D, BU, HWU, WU};
                MemWriteM -> load_store_t'(funct3M) inside {B, HW, W, D};
            }
            else
            {
                MemReadM  -> load_store_t'(funct3M) inside {B, HW, W, BU, HWU};
                MemWriteM -> load_store_t'(funct3M) inside {B, HW, W};
            }
            MemReadM dist {0:=1, 1:=1};
        }

        // Alignment of a load / store (Unpriv §2.6: misaligned accesses in main memory succeed; in I/O they fault):
        // natural, misaligned inside a word, or crossing a word, a cache line or a page. LR / SC / AMO* are never
        // misaligned (they trap in EX) and a byte has no misaligned form. Size = 1 << funct3M[1:0] bytes.
        constraint Alignment
        {
            MisKind dist {K_ALIGNED:=40, K_IN_WORD:=15, K_WORD:=20, K_LINE:=12, K_PAGE:=13};
            (!(MemReadM || MemWriteM) || AmoM || (funct3M[1:0] == 2'd0)) -> (MisKind == K_ALIGNED);
            ((MemReadM || MemWriteM) && (MisKind == K_ALIGNED)) -> ((int'(ALUOutM[2:0]) & ((1 << funct3M[1:0]) - 1)) == 0);
            (MisKind == K_IN_WORD) -> (((int'(ALUOutM[2:0]) & ((1 << funct3M[1:0]) - 1)) != 0) &&
                                       (int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) <= MIS_WORD_BYTES));
            (MisKind == K_WORD) -> ((int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_WORD_BYTES) &&
                                    (int'(ALUOutM[MIS_LINE_OFF_W-1:0]) + (1 << funct3M[1:0]) <= MIS_LINE_BYTES));
            (MisKind == K_LINE) -> ((int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_WORD_BYTES) &&
                                    (int'(ALUOutM[MIS_LINE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_LINE_BYTES) &&
                                    (int'(ALUOutM[11:0]) + (1 << funct3M[1:0]) <= MIS_PAGE_BYTES));
            (MisKind == K_PAGE) -> (int'(ALUOutM[11:0]) + (1 << funct3M[1:0]) > MIS_PAGE_BYTES);
            // A store never reaches a table page, high part included
            ((MemWriteM && !IoWindow && (MisKind == K_PAGE))) -> !((ALUOutM[12 +: MMU_IDX_W] + 1) inside {[TABLE_PA[16:12]:31]});
        }

        // High-part faults need a page whose entry faults right after a valid one (mem_test: leaf table entry 21 valid,
        // 22 leaf beyond RAM, 23 valid, 24 V = 0) or, untranslated, the page below the I/O window (a misaligned
        // access to I/O faults). Stores skip the second: they never reach the pages above the data pages.
        constraint PageEdge
        {
            HiEdge dist {0:=3, 1:=1};
            HiEdge -> (MisKind == K_PAGE);
            (HiEdge && (SatpMode != Bare) && (DataMode != MachineMode)) ->
            {
                !NonCanon;
                addr_region == 1;
                CaseIdx == 0;
                ALUOutM[12 +: 5] inside {21, 23};
            }
            (HiEdge && !((SatpMode != Bare) && (DataMode != MachineMode))) ->
            {
                addr_region == 1;
                ALUOutM[12 +: 5] == 30;
            }
        }

        

        virtual function string convert2str();
            return $sformatf({"Inputs: rst=%0d valid=%0d hit=%0d trap=%0d flush=%0d addr=%0h read=%0d write=%0d f3=%0d data=%0h satp=%s asid=%0h priv=%s ptw=%0d ",
                              "Outputs: valid=%0d read=%0h rd=%s reg_write=%0d exc=%0d tval=%0h part=%s"},
                rst, ValidM, CacheHitM, TrapPendingM, FlushW, ALUOutM, MemReadM, MemWriteM, funct3M, WriteDataM, SatpMode.name(), SatpAsid, DataMode.name(), PTWBusy,
                ValidW, ReadDataW, RdW.name(), RegWriteW, DataExcM, DataTvalM, MisPart.name());
        endfunction: convert2str

        virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
            mem_item other;
            bit ok;
            bit super_ok;

            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a mem_item")
                return 1'b0;
            end

            super_ok  = super.do_compare(rhs, comparer);
            ok = super_ok
                && (this.ValidW       === other.ValidW)
                && (this.DataExcM     === other.DataExcM)
                && (!other.DataExcM   || (this.DataExcCauseM === other.DataExcCauseM))
                && (!other.DataExcM   || (this.DataTvalM === other.DataTvalM))
                && (!other.chk_part   || (this.MisPart === other.LastPart))
                && (this.ITLBWaitF    === other.ITLBWaitF)
                && (this.RefillI      === other.RefillI)
                && (!other.RefillI    || ({this.RefillVPN, this.RefillPPN, this.RefillLevel, this.RefillFlags, this.RefillAsid} ===
                                          {other.RefillVPN, other.RefillPPN, other.RefillLevel, other.RefillFlags, other.RefillAsid}))
                && (this.FaultI       === other.FaultI)
                && (!other.FaultI     || (this.FaultAccI === other.FaultAccI))
                && (!other.chk_readdata || (this.ReadDataW === other.ReadDataW))
                && (this.RdW          === other.RdW)
                && (this.RegWriteW    === other.RegWriteW)
                && (this.SelectorW    === other.SelectorW)
                && (this.PCPlus4W     === other.PCPlus4W)
                && (this.CsrOutW      === other.CsrOutW)
                && (this.ALUOutW      === other.ALUOutW)
                && (this.RdFW         === other.RdFW)
                && (!other.chk_fpuout || (this.FPUOutW === other.FPUOutW))
                && (this.MoveOperationW === other.MoveOperationW)
                && (this.FPURegWriteW === other.FPURegWriteW);
            if(this.DataExcM !== other.DataExcM)
                `uvm_info(get_type_name(), {"DataExcM mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.DataExcM, this.DataExcM)}, UVM_LOW)
            if(other.DataExcM && (this.DataExcCauseM !== other.DataExcCauseM))
                `uvm_info(get_type_name(), {"DataExcCauseM mismatch: ", $sformatf("Expected: %s Actual: %s", other.DataExcCauseM.name(), this.DataExcCauseM.name())}, UVM_LOW)
            if(other.DataExcM && (this.DataTvalM !== other.DataTvalM))
                `uvm_info(get_type_name(), {"DataTvalM mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.DataTvalM, this.DataTvalM)}, UVM_LOW)
            if(other.chk_part && (this.MisPart !== other.LastPart))
                `uvm_info(get_type_name(), {"Crossing access left MEM from the wrong part: ", $sformatf("Expected: %s Actual: %s", other.LastPart.name(), this.MisPart.name())}, UVM_LOW)
            if(this.ITLBWaitF !== other.ITLBWaitF)
                `uvm_info(get_type_name(), {"ITLBWaitF mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.ITLBWaitF, this.ITLBWaitF)}, UVM_LOW)
            if((this.RefillI !== other.RefillI) || (other.RefillI && ({this.RefillVPN, this.RefillPPN, this.RefillLevel, this.RefillFlags, this.RefillAsid} !==
                                                                      {other.RefillVPN, other.RefillPPN, other.RefillLevel, other.RefillFlags, other.RefillAsid})))
                `uvm_info(get_type_name(), {"ITLB refill mismatch: ", $sformatf("Expected: %0d %0h %0h %0d %0h %0h Actual: %0d %0h %0h %0d %0h %0h",
                          other.RefillI, other.RefillVPN, other.RefillPPN, other.RefillLevel, other.RefillFlags, other.RefillAsid,
                          this.RefillI, this.RefillVPN, this.RefillPPN, this.RefillLevel, this.RefillFlags, this.RefillAsid)}, UVM_LOW)
            if((this.FaultI !== other.FaultI) || (other.FaultI && (this.FaultAccI !== other.FaultAccI)))
                `uvm_info(get_type_name(), {"FaultI mismatch: ", $sformatf("Expected: %0d/%0d Actual: %0d/%0d", other.FaultI, other.FaultAccI, this.FaultI, this.FaultAccI)}, UVM_LOW)
            if(this.ValidW !== other.ValidW)
                `uvm_info(get_type_name(), {"ValidW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.ValidW, this.ValidW)}, UVM_LOW)
            if(other.chk_readdata && (this.ReadDataW !== other.ReadDataW))
                `uvm_info(get_type_name(), {"ReadDataW mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.ReadDataW, this.ReadDataW)}, UVM_LOW)
            if(this.RdW !== other.RdW)
                `uvm_info(get_type_name(), {"RdW mismatch: ", $sformatf("Expected: %s Actual: %s", other.RdW.name(), this.RdW.name())}, UVM_LOW)
            if(this.RegWriteW !== other.RegWriteW)
                `uvm_info(get_type_name(), {"RegWriteW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.RegWriteW, this.RegWriteW)}, UVM_LOW)
            if(this.SelectorW !== other.SelectorW)
                `uvm_info(get_type_name(), {"SelectorW mismatch: ", $sformatf("Expected: %s Actual: %s", other.SelectorW.name(), this.SelectorW.name())}, UVM_LOW)
            if(this.PCPlus4W !== other.PCPlus4W)
                `uvm_info(get_type_name(), {"PCPlus4W mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.PCPlus4W, this.PCPlus4W)}, UVM_LOW)
            if(this.CsrOutW !== other.CsrOutW)
                `uvm_info(get_type_name(), {"CsrOutW mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.CsrOutW, this.CsrOutW)}, UVM_LOW)
            if(this.ALUOutW !== other.ALUOutW)
                `uvm_info(get_type_name(), {"ALUOutW mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.ALUOutW, this.ALUOutW)}, UVM_LOW)
            if(this.RdFW !== other.RdFW)
                `uvm_info(get_type_name(), {"RdFW mismatch: ", $sformatf("Expected: %s Actual: %s", other.RdFW.name(), this.RdFW.name())}, UVM_LOW)
            if(other.chk_fpuout && (this.FPUOutW !== other.FPUOutW))
                `uvm_info(get_type_name(), {"FPUOutW mismatch: ", $sformatf("Expected: %0h Actual: %0h", other.FPUOutW, this.FPUOutW)}, UVM_LOW)
            if(this.MoveOperationW !== other.MoveOperationW)
                `uvm_info(get_type_name(), {"MoveOperationW mismatch: ", $sformatf("Expected: %s Actual: %s", other.MoveOperationW.name(), this.MoveOperationW.name())}, UVM_LOW)
            if(this.FPURegWriteW !== other.FPURegWriteW)
                `uvm_info(get_type_name(), {"FPURegWriteW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.FPURegWriteW, this.FPURegWriteW)}, UVM_LOW)
            return ok;
        endfunction:do_compare

        // Full deep copy (used by clone() in the monitor and predictor MCOW).
        // super.do_copy is a no-op here (no field-automation macros), so every
        // field must be copied by hand or clones would come back empty.
        virtual function void do_copy (uvm_object rhs);
            mem_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a mem_item")
                return;
            end
            super.do_copy(rhs);
            // Inputs (*M) + cache response
            this.DataMode = other.DataMode;
            this.PmpCfg = other.PmpCfg;
            this.PmpAddr = other.PmpAddr;
            this.rst            = other.rst;
            this.ValidM         = other.ValidM;
            this.TrapPendingM   = other.TrapPendingM;
            this.FlushW         = other.FlushW;
            this.MemReadM       = other.MemReadM;
            this.StallW         = other.StallW;
            this.CacheHitM      = other.CacheHitM;
            this.DataExcM       = other.DataExcM;
            this.DataExcCauseM  = other.DataExcCauseM;
            this.DataTvalM      = other.DataTvalM;
            this.MisPart        = other.MisPart;
            this.chk_part       = other.chk_part;
            this.LastPart       = other.LastPart;
            this.ALUOutM        = other.ALUOutM;
            this.WriteDataM     = other.WriteDataM;
            this.PCPlus4M       = other.PCPlus4M;
            this.RdM            = other.RdM;
            this.funct3M        = other.funct3M;
            this.RegWriteM      = other.RegWriteM;
            this.CsrOutM        = other.CsrOutM;
            this.SelectorM      = other.SelectorM;
            this.MemWriteM      = other.MemWriteM;
            this.RdFM           = other.RdFM;
            this.FPUOutM        = other.FPUOutM;
            this.MoveOperationM = other.MoveOperationM;
            this.FPURegWriteM   = other.FPURegWriteM;
            this.FpLoadM        = other.FpLoadM;
            this.AmoM           = other.AmoM;
            this.AmoOpM         = other.AmoOpM;
            this.SatpMode       = other.SatpMode;
            this.SatpAsid       = other.SatpAsid;
            this.TLBFlushAnyVA  = other.TLBFlushAnyVA;
            this.TLBFlushAnyAsid = other.TLBFlushAnyAsid;
            this.TLBFlushVPN    = other.TLBFlushVPN;
            this.TLBFlushAsid   = other.TLBFlushAsid;
            this.SatpPpn        = other.SatpPpn;
            this.MStatusSUM     = other.MStatusSUM;
            this.MStatusMXR     = other.MStatusMXR;
            this.TLBFlush       = other.TLBFlush;
            this.FenceIM        = other.FenceIM;
            this.ITLBMissF      = other.ITLBMissF;
            this.VAddrI         = other.VAddrI;
            this.FaultClearI    = other.FaultClearI;
            this.PTWBusy        = other.PTWBusy;
            // Outputs (*W)
            this.ValidW         = other.ValidW;
            this.chk_readdata   = other.chk_readdata;
            this.ReadDataW      = other.ReadDataW;
            this.RdW            = other.RdW;
            this.RegWriteW      = other.RegWriteW;
            this.SelectorW      = other.SelectorW;
            this.PCPlus4W       = other.PCPlus4W;
            this.CsrOutW        = other.CsrOutW;
            this.ALUOutW        = other.ALUOutW;
            this.RdFW           = other.RdFW;
            this.FPUOutW        = other.FPUOutW;
            this.chk_fpuout     = other.chk_fpuout;
            this.MoveOperationW = other.MoveOperationW;
            this.FPURegWriteW   = other.FPURegWriteW;
            this.ITLBWaitF      = other.ITLBWaitF;
            this.RefillI        = other.RefillI;
            this.RefillVPN      = other.RefillVPN;
            this.RefillPPN      = other.RefillPPN;
            this.DTLBHit        = other.DTLBHit;
            this.DTLBVAFault    = other.DTLBVAFault;
            this.PtePmpFault    = other.PtePmpFault;
            this.IoM            = other.IoM;
            this.UncachedM      = other.UncachedM;
            this.UcDone         = other.UcDone;
            this.HitLevel       = other.HitLevel;
            this.HitClass       = other.HitClass;
            this.RefillLevel    = other.RefillLevel;
            this.RefillAsid     = other.RefillAsid;
            this.RefillFlags    = other.RefillFlags;
            this.FaultI         = other.FaultI;
            this.FaultAccI      = other.FaultAccI;
        endfunction:do_copy

        // Copy only the *M inputs (+ rst / CacheHitM). The predictor stamps the
        // expected item with the matching cycle's inputs for readable messaging.
        virtual function void copy_inputs (uvm_object rhs);
            mem_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a mem_item")
                return;
            end
            this.DataMode = other.DataMode;
            this.PmpCfg = other.PmpCfg;
            this.PmpAddr = other.PmpAddr;
            this.rst            = other.rst;
            this.ValidM         = other.ValidM;
            this.TrapPendingM   = other.TrapPendingM;
            this.FlushW         = other.FlushW;
            this.MemReadM       = other.MemReadM;
            this.StallW         = other.StallW;
            this.CacheHitM      = other.CacheHitM;
            this.ALUOutM        = other.ALUOutM;
            this.WriteDataM     = other.WriteDataM;
            this.PCPlus4M       = other.PCPlus4M;
            this.RdM            = other.RdM;
            this.funct3M        = other.funct3M;
            this.RegWriteM      = other.RegWriteM;
            this.CsrOutM        = other.CsrOutM;
            this.SelectorM      = other.SelectorM;
            this.MemWriteM      = other.MemWriteM;
            this.RdFM           = other.RdFM;
            this.FPUOutM        = other.FPUOutM;
            this.MoveOperationM = other.MoveOperationM;
            this.FPURegWriteM   = other.FPURegWriteM;
            this.FpLoadM        = other.FpLoadM;
            this.AmoM           = other.AmoM;
            this.AmoOpM         = other.AmoOpM;
            this.SatpMode       = other.SatpMode;
            this.SatpAsid       = other.SatpAsid;
            this.TLBFlushAnyVA  = other.TLBFlushAnyVA;
            this.TLBFlushAnyAsid = other.TLBFlushAnyAsid;
            this.TLBFlushVPN    = other.TLBFlushVPN;
            this.TLBFlushAsid   = other.TLBFlushAsid;
            this.SatpPpn        = other.SatpPpn;
            this.MStatusSUM     = other.MStatusSUM;
            this.MStatusMXR     = other.MStatusMXR;
            this.TLBFlush       = other.TLBFlush;
            this.FenceIM        = other.FenceIM;
            this.ITLBMissF      = other.ITLBMissF;
            this.VAddrI         = other.VAddrI;
            this.FaultClearI    = other.FaultClearI;
            this.PTWBusy        = other.PTWBusy;
        endfunction:copy_inputs


    endclass: mem_item



endpackage:mem_item_pkg
