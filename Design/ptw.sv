// =============================================================================
// ptw.sv
// -----------------------------------------------------------------------------
// Page-table walker shared by the instruction and data TLBs (Svade): Sv32 on
// RV32; Sv39 / Sv48 / Sv57 on RV64, chosen by satp.MODE at the start of each
// walk (Priv §12.3.2).
//
// Responsibilities:
//   - Take one TLB miss at a time (the data side wins over the instruction
//     side) and walk vm_levels(SatpMode) table levels, one PTE read per level
//   - Latch the satp mode, root PPN and ASID at walk start: a satp write during
//     a walk cannot change it, and the refill is tagged with the walk's ASID
//   - Read each PTE through the D-cache CPU port; a PTE address that fails
//     PMA/PMP (PtwAddrFault) is not read and ends the walk with an access fault
//   - Apply the structural rules of the translation process (Priv §12.3.2 steps
//     3, 4, 7; §12.4.1 reserved, N and PBMT bits): invalid PTE, R=0 with W=1,
//     reserved/N/PBMT bits, non-leaf at level 0, non-leaf with D/A/U set,
//     misaligned superpage
//   - Refill the requesting TLB with the raw leaf (permission, U/SUM/MXR and
//     A/D checks happen in the TLB lookup); PTEs are never written
//   - Hold a walk fault (page or access) until the requester clears it
//
// The caller must not request a walk for a side whose fault is held.
// =============================================================================
import shared_pkg::*;

module ptw
#(
    parameter int DATA_WIDTH = 32                   // XLEN; the PTE is DATA_WIDTH bits (4 B / 8 B)
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input logic clk,
    input logic rst,                                // Active-low async

    // ── TLB miss requests ───────────────────────────────────────────────────────
    input  logic                     ReqI,          // ITLB miss
    input  logic                     ReqD,          // DTLB miss (wins over ReqI)
    input  logic [DATA_WIDTH-1:0]    VAddrI,        // ITLB miss address
    input  logic [DATA_WIDTH-1:0]    VAddrD,        // DTLB miss address
    input  vm_mode_t                 SatpMode,      // Translation mode, latched at walk start
    input  logic [MMU_PPN_W-1:0]     SatpPpn,       // Root page table PPN, latched at walk start
    input  logic [MMU_ASID_W-1:0]    SatpAsid,      // ASID, latched at walk start

    // ── PTE read on the D-cache CPU port ────────────────────────────────────────
    output logic                     PtwReadEn,     // PTE read request
    output logic [MMU_PA_W-1:0]      PtwAddr,       // PTE physical address
    input  logic                     PtwAddrFault,  // PtwAddr fails PMA/PMP: nothing is read
    input  logic                     PtwReadDone,   // PTE read data valid
    input  logic [DATA_WIDTH-1:0]    PtwReadData,   // PTE

    // ── TLB refill ──────────────────────────────────────────────────────────────
    output logic                     RefillI,       // Refill the ITLB (one-cycle pulse)
    output logic                     RefillD,       // Refill the DTLB (one-cycle pulse)
    output logic [MMU_VPN_W-1:0]     RefillVPN,     // Refill virtual page number
    output logic [MMU_PPN_W-1:0]     RefillPPN,     // Refill physical page number
    output logic [2:0]               RefillLevel,   // Leaf level: 0 = 4 KiB, 1 = 4 MiB / 2 MiB, 2 = 1 GiB, ...
    output logic [6:0]               RefillFlags,   // Refill {G, D, A, U, X, W, R}
    output logic [MMU_ASID_W-1:0]    RefillAsid,    // ASID of the walk

    // ── Walk faults ─────────────────────────────────────────────────────────────
    output logic                     FaultI,        // Held ITLB walk fault
    output logic                     FaultAccI,     // ... is an access fault (else page fault)
    output logic                     FaultD,        // Held DTLB walk fault
    output logic                     FaultAccD,     // ... is an access fault (else page fault)
    input  logic                     FaultClearI,   // Requester consumed FaultI
    input  logic                     FaultClearD,   // Requester consumed FaultD

    // ── Status ──────────────────────────────────────────────────────────────────
    output logic                     PTWBusy        // Walk in progress or a request pending
);

    // ─── State ─────────────────────────────────────────────────────────────────
    typedef enum logic {PTW_IDLE, PTW_READ} ptw_state_t;

    ptw_state_t State;
    logic                  ForI;                    // Walk serves the ITLB
    logic [MMU_VPN_W-1:0]  VA;                      // VPN being translated
    logic [2:0]            Level;                   // Level of the table being read, 0 = leaf table
    logic [MMU_PPN_W-1:0]  Base;                    // PPN of the table being read
    logic [MMU_ASID_W-1:0] Asid;                    // ASID of the walk

    // ─── PTE fields (Priv §12.3.2, §12.4.1); RSW [9:8] is never read ───────────
    logic Valid;
    logic Readable;
    logic Writable;
    logic Executable;
    logic User;
    logic Global;
    logic Accessed;
    logic Dirty;
    logic [MMU_PPN_W-1:0] PhysPageNum;
    logic       Napot;                              // N, bit 63 (no Svnapot)
    logic [1:0] Pbmt;                               // PBMT, bits 62:61 (no Svpbmt)
    logic [6:0] Reserved;                           // Bits 60:54

    // Bits the walker never reads: page offsets, VA above the widest mode, RSW.
    // The name matches Verilator's default *unused* pattern (lower case); no lint waiver.
    logic unused_bits;

    if (DATA_WIDTH == 64)
    begin:gen_pte64
        assign Napot    = PtwReadData[63];
        assign Pbmt     = PtwReadData[62:61];
        assign Reserved = PtwReadData[60:54];
        assign unused_bits = ^{VAddrI[63:57], VAddrI[11:0], VAddrD[63:57], VAddrD[11:0], PtwReadData[9:8]};
    end:gen_pte64
    else
    begin:gen_pte32
        assign Napot    = 1'b0;
        assign Pbmt     = 2'b00;
        assign Reserved = 7'b0;
        assign unused_bits = ^{VAddrI[11:0], VAddrD[11:0], PtwReadData[9:8]};
    end:gen_pte32

    // ─── PTE evaluation (steps 3-5 and 7 of the translation process) ──────────
    logic Evaluate;
    logic Invalid;
    logic Pointer;
    logic Misaligned;
    logic Descend;
    logic Leaf;
    logic WalkFault;
    logic [MMU_IDX_W-1:0] VpnSeg;                   // VPN[Level]
    logic [MMU_PPN_W-1:0] SuperMask;                // Low Level*MMU_IDX_W PPN bits

    always_comb
    begin
        Valid       = PtwReadData[0];
        Readable    = PtwReadData[1];
        Writable    = PtwReadData[2];
        Executable  = PtwReadData[3];
        User        = PtwReadData[4];
        Global      = PtwReadData[5];
        Accessed    = PtwReadData[6];
        Dirty       = PtwReadData[7];
        PhysPageNum = PtwReadData[MMU_PPN_W+9:10];

        VpnSeg     = MMU_IDX_W'(VA >> (Level * MMU_IDX_W));
        SuperMask  = (MMU_PPN_W'(1) << (Level * MMU_IDX_W)) - MMU_PPN_W'(1);

        Evaluate   = (State == PTW_READ) && !PtwAddrFault && PtwReadDone;
        Invalid    = !Valid || (!Readable && Writable) || Napot || (Pbmt != 2'b00) || (Reserved != 7'b0);
        Pointer    = !Readable && !Executable;     // Non-leaf PTE (R=0, X=0)
        Misaligned = (PhysPageNum & SuperMask) != '0;  // Spike mmu.cc:782
        Descend    = Evaluate && !Invalid && Pointer && (Level != 3'd0) && !(Dirty || Accessed || User);
        Leaf       = Evaluate && !Invalid && !Pointer && !Misaligned;
        WalkFault  = ((State == PTW_READ) && PtwAddrFault) || (Evaluate && !Descend && !Leaf);

        // ─── Outputs ───────────────────────────────────────────────────────────────
        PtwAddr     = {Base, VpnSeg, MMU_PTE_OFF_W'(0)};
        PtwReadEn   = (State == PTW_READ) && !PtwAddrFault;
        RefillI     = Leaf && ForI;
        RefillD     = Leaf && !ForI;
        RefillVPN   = VA;
        RefillPPN   = PhysPageNum;
        RefillLevel = Level;
        RefillFlags = {Global, Dirty, Accessed, User, Executable, Writable, Readable};
        RefillAsid  = Asid;
        PTWBusy     = (State == PTW_READ) || ReqI || ReqD;
    end

    always_ff @(posedge clk or negedge rst)
    begin
        if (!rst)
        begin
            State     <= PTW_IDLE;
            ForI      <= 1'b0;
            VA        <= '0;
            Level     <= 3'd0;
            Base      <= '0;
            Asid      <= '0;
            FaultI    <= 1'b0;
            FaultAccI <= 1'b0;
            FaultD    <= 1'b0;
            FaultAccD <= 1'b0;
        end
        else
        begin
            if (State == PTW_IDLE)
            begin
                if (ReqD || ReqI)
                begin
                    State <= PTW_READ;
                    ForI  <= !ReqD;
                    VA    <= ReqD ? VAddrD[MMU_VPN_W+11:12] : VAddrI[MMU_VPN_W+11:12];
                    Level <= 3'(vm_levels(SatpMode) - 1);
                    Base  <= SatpPpn;
                    Asid  <= SatpAsid;
                end
            end
            else if (Descend)
            begin
                Base  <= PhysPageNum;
                Level <= Level - 3'd1;
            end
            else if (Leaf || WalkFault)
            begin
                State <= PTW_IDLE;
            end

            if (WalkFault && ForI)
            begin
                FaultI    <= 1'b1;
                FaultAccI <= PtwAddrFault;
            end
            else if (FaultClearI)
            begin
                FaultI    <= 1'b0;
                FaultAccI <= 1'b0;
            end

            if (WalkFault && !ForI)
            begin
                FaultD    <= 1'b1;
                FaultAccD <= PtwAddrFault;
            end
            else if (FaultClearD)
            begin
                FaultD    <= 1'b0;
                FaultAccD <= 1'b0;
            end
        end
    end

endmodule
