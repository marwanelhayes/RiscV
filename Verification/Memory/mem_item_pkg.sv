// =============================================================================
// mem_item_pkg.sv
// -----------------------------------------------------------------------------
// Memory stage sequence item package for UVM verification.
// =============================================================================
package mem_item_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;

    // Sv32 page tables of mem_test (RV32): root at TABLE_PA, its one leaf table
    // at TABLE_PA + 4 KiB, both in the top 8 KiB of RAM, which no store reaches
    localparam logic [33:0] TABLE_PA = (34'd1 << FINAL_ADDR_WIDTH) - 34'h2000;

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
        rand logic OverflowM;
        rand logic UnderflowM;
        rand logic NaNM;
        rand logic InfM;
        rand logic ZeroM;
        rand logic InvalidDivM;
        rand logic [FINAL_FLP_WIDTH-1:0] FPUOutM;
        rand move_operation_t MoveOperationM;
        rand logic FPURegWriteM;
        rand logic AmoM;                 // A extension instruction
        rand amo_op_t AmoOpM;            // its operation
        rand bit reuse_lr_addr;          // SC targets the last LR address
        rand logic SatpMode;             // satp.MODE = Sv32
        rand logic MStatusSUM;
        rand logic MStatusMXR;
        rand logic TLBFlush;             // SFENCE.VMA / satp write committed before this instruction
        rand bit [9:0] Vpn1;             // root index of a translated access (mem_test tables)
        logic [21:0] SatpPpn;            // root table (driven by the interface)
        static logic signed [FINAL_DATA_WIDTH-1:0] last_lr_addr = '0;

        // Cache hit response (DUT output). 0 = cache miss, pipeline stalls and
        // the *M inputs are held until the refill completes (CacheHitM == 1).
        logic CacheHitM;
        logic DataExcM;                  // PMP or RAM access fault (output of the memory stage)
        exc_cause_t DataExcCauseM;
        logic StallW;
        logic FlushW;
        logic FenceIM;

        // ITLB side of the walker: request (driven by the mem_top ITLB stand-in) and answer
        logic ITLBMissF;
        logic [FINAL_DATA_WIDTH-1:0] VAddrI;
        logic FaultClearI;
        logic PTWBusy;
        logic ITLBWaitF;
        logic RefillI;
        logic [19:0] RefillVPN;
        logic [21:0] RefillPPN;
        logic RefillMega;
        logic [5:0] RefillFlags;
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
        logic OverflowW;
        logic UnderflowW;
        logic NaNW;
        logic InfW;    
        logic ZeroW;
        logic InvalidDivW;
        logic [FINAL_FLP_WIDTH-1:0] FPUOutW;
        move_operation_t MoveOperationW;
        logic FPURegWriteW;

        // Compare mask set by the predictor: ReadDataW is only architectural
        // for a load (for any other instruction it is a don't-care).
        bit chk_readdata = 1;


        constraint PmpProfile
        {
            foreach (PmpCfg[i])
                if (i == 0)
                    PmpCfg[i] inside {8'h18, 8'h19, 8'h1b, 8'h1c, 8'h1f, 8'h98, 8'h9f};
                else
                    PmpCfg[i] == 0;
            foreach (PmpAddr[i])
                PmpAddr[i] == ((i == 0) ? '1 : '0);
        }

        //Insert random resets at random times
        constraint LowResetProb 
        {
            rst dist {0:=5,1:=200};
        }

        // Most accesses stay in the low 4 KiB so the small cache still hits; the rest of RAM and
        // addresses outside it (access faults) are drawn too
        // A translated access keeps the same regions in VA[21:0] below root entry Vpn1
        constraint AddrRegion
        {
            addr_region dist {0:=70, 1:=20, 2:=10};
            (addr_region == 0) && !(SatpMode && (DataMode != MachineMode)) -> ((ALUOutM >> 12) == 0);
            (addr_region == 1) && !(SatpMode && (DataMode != MachineMode)) -> (((ALUOutM >> 12) != 0) && ((ALUOutM >> FINAL_ADDR_WIDTH) == 0));
            (addr_region == 0) && SatpMode && (DataMode != MachineMode) -> ((ALUOutM[21:0] >> 12) == 0) && (ALUOutM[31:22] == Vpn1);
            (addr_region == 1) && SatpMode && (DataMode != MachineMode) -> ((ALUOutM[21:0] >> 12) != 0) &&
                                                                         ((ALUOutM[21:0] >> FINAL_ADDR_WIDTH) == 0) && (ALUOutM[31:22] == Vpn1);
            (addr_region == 2) -> ((ALUOutM >> FINAL_ADDR_WIDTH) != 0);
        }

        // Sv32 exists on RV32 only. Root entries 0-7 hold one case each (mem_test);
        // flushes happen between memory instructions (they commit from a CSR / SFENCE.VMA).
        // No store reaches the page tables, so a TLB entry never goes stale.
        constraint Mmu
        {
            if (FINAL_DATA_WIDTH == 64)
            {
                !SatpMode;
                !MStatusSUM;
                !MStatusMXR;
                !TLBFlush;
            }
            SatpMode dist {0:=1, 1:=3};
            TLBFlush dist {0:=97, 1:=3};
            TLBFlush -> (!MemReadM && !MemWriteM);
            Vpn1 dist {0:=60, [1:7]:=35, [8:1023]:=5};
            MemWriteM -> (ALUOutM[21:13] != TABLE_PA[21:13]);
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

        // Legal access sizes for the XLEN (LWU/LD/SD are RV64 only), and
        // natural alignment for accesses that can reach the cache.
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
            !TrapPendingM && (MemReadM || MemWriteM) && (funct3M[1:0] == 2'd1) -> ALUOutM[0]   == 1'b0;
            !TrapPendingM && (MemReadM || MemWriteM) && (funct3M[1:0] == 2'd2) -> ALUOutM[1:0] == 2'b00;
            !TrapPendingM && (MemReadM || MemWriteM) && (funct3M[1:0] == 2'd3) -> ALUOutM[2:0] == 3'b000;
            MemReadM dist {0:=1, 1:=1};
        }

        

        virtual function string convert2str();
            return $sformatf({"Inputs: rst=%0d valid=%0d hit=%0d trap=%0d flush=%0d addr=%0h read=%0d write=%0d f3=%0d data=%0h ",
                              "Outputs: valid=%0d read=%0h rd=%s reg_write=%0d"},
                rst, ValidM, CacheHitM, TrapPendingM, FlushW, ALUOutM, MemReadM, MemWriteM, funct3M, WriteDataM,
                ValidW, ReadDataW, RdW.name(), RegWriteW);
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
                && (this.ITLBWaitF    === other.ITLBWaitF)
                && (this.RefillI      === other.RefillI)
                && (!other.RefillI    || ({this.RefillVPN, this.RefillPPN, this.RefillMega, this.RefillFlags} ===
                                          {other.RefillVPN, other.RefillPPN, other.RefillMega, other.RefillFlags}))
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
                && (this.OverflowW    === other.OverflowW)
                && (this.UnderflowW   === other.UnderflowW)
                && (this.NaNW         === other.NaNW)
                && (this.InfW         === other.InfW)
                && (this.ZeroW        === other.ZeroW)
                && (this.InvalidDivW  === other.InvalidDivW)
                && (this.FPUOutW      === other.FPUOutW)
                && (this.MoveOperationW === other.MoveOperationW)
                && (this.FPURegWriteW === other.FPURegWriteW);
            if(this.DataExcM !== other.DataExcM)
                `uvm_info(get_type_name(), {"DataExcM mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.DataExcM, this.DataExcM)}, UVM_LOW)
            if(other.DataExcM && (this.DataExcCauseM !== other.DataExcCauseM))
                `uvm_info(get_type_name(), {"DataExcCauseM mismatch: ", $sformatf("Expected: %s Actual: %s", other.DataExcCauseM.name(), this.DataExcCauseM.name())}, UVM_LOW)
            if(this.ITLBWaitF !== other.ITLBWaitF)
                `uvm_info(get_type_name(), {"ITLBWaitF mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.ITLBWaitF, this.ITLBWaitF)}, UVM_LOW)
            if((this.RefillI !== other.RefillI) || (other.RefillI && ({this.RefillVPN, this.RefillPPN, this.RefillMega, this.RefillFlags} !==
                                                                      {other.RefillVPN, other.RefillPPN, other.RefillMega, other.RefillFlags})))
                `uvm_info(get_type_name(), {"ITLB refill mismatch: ", $sformatf("Expected: %0d %0h %0h %0d %0h Actual: %0d %0h %0h %0d %0h",
                          other.RefillI, other.RefillVPN, other.RefillPPN, other.RefillMega, other.RefillFlags,
                          this.RefillI, this.RefillVPN, this.RefillPPN, this.RefillMega, this.RefillFlags)}, UVM_LOW)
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
            if(this.OverflowW !== other.OverflowW)
                `uvm_info(get_type_name(), {"OverflowW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.OverflowW, this.OverflowW)}, UVM_LOW)
            if(this.UnderflowW !== other.UnderflowW)
                `uvm_info(get_type_name(), {"UnderflowW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.UnderflowW, this.UnderflowW)}, UVM_LOW)
            if(this.NaNW !== other.NaNW)
                `uvm_info(get_type_name(), {"NaNW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.NaNW, this.NaNW)}, UVM_LOW)
            if(this.InfW !== other.InfW)
                `uvm_info(get_type_name(), {"InfW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.InfW, this.InfW)}, UVM_LOW)
            if(this.ZeroW !== other.ZeroW)
                `uvm_info(get_type_name(), {"ZeroW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.ZeroW, this.ZeroW)}, UVM_LOW)
            if(this.InvalidDivW !== other.InvalidDivW)
                `uvm_info(get_type_name(), {"InvalidDivW mismatch: ", $sformatf("Expected: %0d Actual: %0d", other.InvalidDivW, this.InvalidDivW)}, UVM_LOW)
            if(this.FPUOutW !== other.FPUOutW)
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
            this.OverflowM      = other.OverflowM;
            this.UnderflowM     = other.UnderflowM;
            this.NaNM           = other.NaNM;
            this.InfM           = other.InfM;
            this.ZeroM          = other.ZeroM;
            this.InvalidDivM    = other.InvalidDivM;
            this.FPUOutM        = other.FPUOutM;
            this.MoveOperationM = other.MoveOperationM;
            this.FPURegWriteM   = other.FPURegWriteM;
            this.AmoM           = other.AmoM;
            this.AmoOpM         = other.AmoOpM;
            this.SatpMode       = other.SatpMode;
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
            this.OverflowW      = other.OverflowW;
            this.UnderflowW     = other.UnderflowW;
            this.NaNW           = other.NaNW;
            this.InfW           = other.InfW;
            this.ZeroW          = other.ZeroW;
            this.InvalidDivW    = other.InvalidDivW;
            this.FPUOutW        = other.FPUOutW;
            this.MoveOperationW = other.MoveOperationW;
            this.FPURegWriteW   = other.FPURegWriteW;
            this.ITLBWaitF      = other.ITLBWaitF;
            this.RefillI        = other.RefillI;
            this.RefillVPN      = other.RefillVPN;
            this.RefillPPN      = other.RefillPPN;
            this.RefillMega     = other.RefillMega;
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
            this.OverflowM      = other.OverflowM;
            this.UnderflowM     = other.UnderflowM;
            this.NaNM           = other.NaNM;
            this.InfM           = other.InfM;
            this.ZeroM          = other.ZeroM;
            this.InvalidDivM    = other.InvalidDivM;
            this.FPUOutM        = other.FPUOutM;
            this.MoveOperationM = other.MoveOperationM;
            this.FPURegWriteM   = other.FPURegWriteM;
            this.AmoM           = other.AmoM;
            this.AmoOpM         = other.AmoOpM;
            this.SatpMode       = other.SatpMode;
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
