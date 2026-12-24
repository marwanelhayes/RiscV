// Used by mem_agent_pkg, mem_driver_pkg, mem_flat_predictor_pkg, mem_interface, mem_monitor_pkg, mem_scoreboard_pkg, mem_seq_pkg, mem_subscriber_pkg, mem_test_pkg and mem_top.
package mem_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    localparam int TABLE_LEVELS = (FINAL_DATA_WIDTH == 64) ? 5 : 2;
    localparam int IO_PAGES = 1;
    localparam logic [63:0] IO_LIMIT = 64'd1 << FINAL_ADDR_WIDTH;
    localparam logic [63:0] IO_BASE  = IO_LIMIT - 64'(IO_PAGES * 4096);
    localparam logic [33:0] TABLE_PA = (34'd1 << FINAL_ADDR_WIDTH) - 34'((TABLE_LEVELS + IO_PAGES) * 4096);
    localparam int PTE_BYTES = FINAL_DATA_WIDTH / 8;
    localparam int CASES = (FINAL_DATA_WIDTH == 64) ? 10 : 7;

    typedef enum {K_ALIGNED, K_IN_WORD, K_WORD, K_LINE, K_PAGE} mis_kind_t;
    localparam int MIS_WORD_BYTES = FINAL_DATA_WIDTH / 8;
    localparam int MIS_LINE_BYTES = CACHE_LINE_WORDS * MIS_WORD_BYTES;
    localparam int MIS_PAGE_BYTES = 4096;
    localparam int MIS_BYTE_OFF_W = $clog2(MIS_WORD_BYTES);
    localparam int MIS_LINE_OFF_W = $clog2(MIS_LINE_BYTES);

    // Classifies an access of size bytes at va from its address alone.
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

    // Returns the physical page number of the table at a level (0 is the leaf table).
    function automatic logic [MMU_PPN_W-1:0] table_ppn (int level);
        return MMU_PPN_W'((TABLE_PA >> 12) + 34'(TABLE_LEVELS - 1 - level));
    endfunction:table_ppn

    // Used by mem_agent, mem_driver, mem_monitor, mem_scoreboard, mem_seq and mem_subscriber as the transaction type.
    class mem_item extends uvm_sequence_item;
        
        `uvm_object_utils(mem_item)

        // Constructs the memory item with the given name.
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
        rand bit [1:0] addr_region;
        static bit no_io_window = 0;
        static bit dut_has_io = 1;
        rand bit IoWindow;
        rand mis_kind_t MisKind;
        rand bit HiEdge;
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
        rand logic [FINAL_FLP_WIDTH-1:0] FpStoreDataM;
        rand move_operation_t MoveOperationM;
        rand logic FPURegWriteM;
        rand logic FpLoadM;
        rand logic AmoM;
        rand amo_op_t AmoOpM;
        rand bit reuse_lr_addr;
        rand bit AmoMisaligned;
        rand logic MStatusSUM;
        rand logic MStatusMXR;
        rand logic TLBFlush;
        rand bit [9:0] CaseIdx;
        rand bit [2:0] TgtLevel;
        rand bit NonCanon;
        rand vm_mode_t SatpMode;
        rand logic [MMU_ASID_W-1:0] SatpAsid;
        logic [MMU_PPN_W-1:0] SatpPpn;
        rand logic TLBFlushAnyVA;
        rand logic TLBFlushAnyAsid;
        rand logic [MMU_VPN_W-1:0] TLBFlushVPN;
        rand logic [MMU_ASID_W-1:0] TLBFlushAsid;
        rand bit Na4Pmp;
        rand bit [2:0] NaLevel;
        rand bit [4:0] NaEntry;
        static logic signed [FINAL_DATA_WIDTH-1:0] last_lr_addr = '0;

        logic CacheHitM;
        logic CacheHitC;
        logic DataExcM;
        exc_cause_t DataExcCauseM;
        logic [FINAL_DATA_WIDTH-1:0] DataTvalM;
        mis_state_t MisPart;
        logic StallW;
        logic FlushW;
        logic FenceIM;
        logic FenceReq = 1'b0;
        axi_resp_t InjResp = AXI_OKAY;
        logic [63:0] InjLo = '0;
        logic [63:0] InjHi = '1;
        logic [1:0] AxiReq;
        logic [5:0] Busy;

        logic ITLBMissF;
        logic [FINAL_DATA_WIDTH-1:0] VAddrI;
        logic FaultClearI;
        logic PTWBusy;
        logic DTLBHit;
        logic DTLBVAFault;
        logic PtePmpFault;
        logic IoM, UncachedM, UcDone;
        logic [2:0] HitLevel;
        logic [2:0] HitClass;
        logic ITLBWaitF;
        logic RefillI;
        logic [MMU_VPN_W-1:0] RefillVPN;
        logic [MMU_PPN_W-1:0] RefillPPN;
        logic [2:0] RefillLevel;
        logic [6:0] RefillFlags;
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

        bit chk_readdata = 1;
        bit chk_fpuout = 1;
        bit chk_part = 0;
        bit chk_exc = 1;
        mis_state_t LastPart;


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

        constraint LowResetProb 
        {
            rst dist {0:=5,1:=200};
        }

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

        constraint IoWindowAddr
        {
            no_io_window -> (IoWindow == 0);
            IoWindow dist {0:=8, 1:=2};
            IoWindow -> (!(SatpMode != Bare && DataMode != MachineMode) && (addr_region == 1) &&
                         ($unsigned(ALUOutM) >= IO_BASE) && ($unsigned(ALUOutM) < IO_LIMIT));
        }

        constraint TrapPendingProb { TrapPendingM dist {0:=95, 1:=5}; }

        constraint WriteRegNotZero
        {
            RegWriteM == 1 -> RdM != zero;
        }

        constraint BubbleIsInert
        {
            !ValidM -> (!MemReadM && !MemWriteM && !RegWriteM && !FPURegWriteM && !AmoM);
            (MemReadM && MemWriteM) -> AmoM;
        }

        constraint FpLoadShape
        {
            FpLoadM dist {0:=90, 1:=10};
            FpLoadM -> (ValidM && MemReadM && !MemWriteM && !AmoM && FPURegWriteM && !RegWriteM &&
                        (SelectorM == MemToReg) && (load_store_t'(funct3M) inside {W, D}));
        }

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

        // Sets the last LR address when an LR commits without a trap.
        function void post_randomize();
            if(AmoM && !TrapPendingM && (AmoOpM == AMO_LR) && !AmoMisaligned)
                last_lr_addr = ALUOutM;
        endfunction:post_randomize

        constraint LegalAccess
        {
            if(FINAL_DATA_WIDTH == 64)
            {
                MemReadM  -> load_store_t'(funct3M) inside {B, HW, W, D, BU, HWU, WU};
                MemWriteM -> load_store_t'(funct3M) inside {B, HW, W, D};
            }
            else
            {
                MemReadM  -> (load_store_t'(funct3M) inside {B, HW, W, BU, HWU}) || (FpLoadM && (load_store_t'(funct3M) == D));
                MemWriteM -> load_store_t'(funct3M) inside {B, HW, W, D};
                AmoM      -> (load_store_t'(funct3M) == W);
                ((MemReadM || MemWriteM) && (funct3M[1:0] == 2'd3)) -> (ALUOutM[1:0] == 2'b00);
            }
            MemReadM dist {0:=1, 1:=1};
        }

        constraint Alignment
        {
            MisKind dist {K_ALIGNED:=40, K_IN_WORD:=15, K_WORD:=20, K_LINE:=12, K_PAGE:=13};
            AmoMisaligned dist {0:=85, 1:=15};
            (!(MemReadM || MemWriteM) || (AmoM && !AmoMisaligned) || (funct3M[1:0] == 2'd0)) -> (MisKind == K_ALIGNED);
            ((MemReadM || MemWriteM) && (MisKind == K_ALIGNED)) -> ((int'(ALUOutM[2:0]) & ((1 << funct3M[1:0]) - 1)) == 0);
            (MisKind == K_IN_WORD) -> (((int'(ALUOutM[2:0]) & ((1 << funct3M[1:0]) - 1)) != 0) &&
                                       (int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) <= MIS_WORD_BYTES));
            (MisKind == K_WORD) -> ((int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_WORD_BYTES) &&
                                    (int'(ALUOutM[MIS_LINE_OFF_W-1:0]) + (1 << funct3M[1:0]) <= MIS_LINE_BYTES));
            (MisKind == K_LINE) -> ((int'(ALUOutM[MIS_BYTE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_WORD_BYTES) &&
                                    (int'(ALUOutM[MIS_LINE_OFF_W-1:0]) + (1 << funct3M[1:0]) > MIS_LINE_BYTES) &&
                                    (int'(ALUOutM[11:0]) + (1 << funct3M[1:0]) <= MIS_PAGE_BYTES));
            (MisKind == K_PAGE) -> (int'(ALUOutM[11:0]) + (1 << funct3M[1:0]) > MIS_PAGE_BYTES);
            ((MemWriteM && !IoWindow && (MisKind == K_PAGE))) -> !((ALUOutM[12 +: MMU_IDX_W] + 1) inside {[TABLE_PA[16:12]:31]});
        }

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

        

        // Formats the inputs and outputs of the item as a string.
        virtual function string convert2str();
            return $sformatf({"Inputs: rst=%0d valid=%0d hit=%0d trap=%0d flush=%0d addr=%0h read=%0d write=%0d f3=%0d data=%0h satp=%s asid=%0h priv=%s ptw=%0d ",
                              "Outputs: valid=%0d read=%0h rd=%s reg_write=%0d exc=%0d tval=%0h part=%s"},
                rst, ValidM, CacheHitM, TrapPendingM, FlushW, ALUOutM, MemReadM, MemWriteM, funct3M, WriteDataM, SatpMode.name(), SatpAsid, DataMode.name(), PTWBusy,
                ValidW, ReadDataW, RdW.name(), RegWriteW, DataExcM, DataTvalM, MisPart.name());
        endfunction: convert2str

        // Compares this item (actual) against rhs (expected) field by field.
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
                && (!other.chk_exc    || ((this.DataExcM === other.DataExcM) &&
                                          (!other.DataExcM || ((this.DataExcCauseM === other.DataExcCauseM) &&
                                                               (this.DataTvalM === other.DataTvalM)))))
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
        virtual function void do_copy (uvm_object rhs);
            mem_item other;
            if(!$cast(other, rhs))
            begin
                `uvm_fatal(get_type_name(), "rhs is not a mem_item")
                return;
            end
            super.do_copy(rhs);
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
            this.CacheHitC      = other.CacheHitC;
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
            this.FpStoreDataM   = other.FpStoreDataM;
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
            this.FenceReq       = other.FenceReq;
            this.InjResp        = other.InjResp;
            this.InjLo          = other.InjLo;
            this.InjHi          = other.InjHi;
            this.AxiReq         = other.AxiReq;
            this.Busy           = other.Busy;
            this.chk_exc        = other.chk_exc;
            this.ITLBMissF      = other.ITLBMissF;
            this.VAddrI         = other.VAddrI;
            this.FaultClearI    = other.FaultClearI;
            this.PTWBusy        = other.PTWBusy;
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

        // Copies only the *M inputs, the reset flag and CacheHitM from rhs.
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
            this.CacheHitC      = other.CacheHitC;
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
            this.FpStoreDataM   = other.FpStoreDataM;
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
