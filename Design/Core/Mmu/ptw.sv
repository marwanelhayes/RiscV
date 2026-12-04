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
    parameter int DATA_WIDTH = 32,                  // XLEN; the PTE is DATA_WIDTH bits (4 B / 8 B)
    parameter int VPN_W      = 20,                  // widest VPN: 20 (Sv32) / 45 (Sv57)
    parameter int VPN_IDX_W  = 10,                  // VPN bits per level: 10 (Sv32) / 9 (Sv39, Sv48, Sv57)
    parameter int PPN_W      = 22,                  // PTE PPN bits: 22 / 44
    parameter int ASID_W     = 9,                   // ASIDMAX: 9 / 16
    parameter int PTE_OFF_W  = 2                    // log2 of the PTE size in bytes: 2 / 3
)
(
    // ─── Clock and reset ───────────────────────────────────────────────────────
    input  logic                      clk,
    input  logic                      rst,          // Active-low async

    // ── TLB miss requests ───────────────────────────────────────────────────────
    input  logic                      ReqI,         // ITLB miss
    input  logic                      ReqD,         // DTLB miss (wins over ReqI)
    input  logic     [DATA_WIDTH-1:0] VAddrI,       // ITLB miss address
    input  logic     [DATA_WIDTH-1:0] VAddrD,       // DTLB miss address
    input  vm_mode_t                  SatpMode,     // Translation mode, latched at walk start
    input  logic     [PPN_W-1:0]      SatpPpn,      // Root page table PPN, latched at walk start
    input  logic     [ASID_W-1:0]     SatpAsid,     // ASID, latched at walk start

    // ── PTE read on the D-cache CPU port ────────────────────────────────────────
    output logic                      PtwReadEn,    // PTE read request
    output logic     [PPN_W+11:0]     PtwAddr,      // PTE physical address
    input  logic                      PtwAddrFault, // PtwAddr fails PMA/PMP: nothing is read
    input  logic                      PtwReadDone,  // PTE read data valid
    input  logic     [DATA_WIDTH-1:0] PtwReadData,  // PTE

    // ── TLB refill ──────────────────────────────────────────────────────────────
    output logic                      RefillI,      // Refill the ITLB (one-cycle pulse)
    output logic                      RefillD,      // Refill the DTLB (one-cycle pulse)
    output logic     [VPN_W-1:0]      RefillVPN,    // Refill virtual page number
    output logic     [PPN_W-1:0]      RefillPPN,    // Refill physical page number
    output logic     [2:0]            RefillLevel,  // Leaf level: 0 = 4 KiB, 1 = 4 MiB / 2 MiB, 2 = 1 GiB, ...
    output logic     [6:0]            RefillFlags,  // Refill {G, D, A, U, X, W, R}
    output logic     [ASID_W-1:0]     RefillAsid,   // ASID of the walk

    // ── Walk faults ─────────────────────────────────────────────────────────────
    output logic                      FaultI,       // Held ITLB walk fault
    output logic                      FaultAccI,    // ... is an access fault (else page fault)
    output logic                      FaultD,       // Held DTLB walk fault
    output logic                      FaultAccD,    // ... is an access fault (else page fault)
    input  logic                      FaultClearI,  // Requester consumed FaultI
    input  logic                      FaultClearD,  // Requester consumed FaultD

    // ── Status ──────────────────────────────────────────────────────────────────
    output logic                      PTWBusy       // Walk in progress or a request pending
);

    localparam int PA_W   = PPN_W + 12;             // translated PA: 34 / 56
    localparam int LEVELS = VPN_W / VPN_IDX_W;      // Sv32: 2, Sv57: 5

    ptw_state_t State;
    logic              ForI;                    // Walk serves the ITLB
    logic [VPN_W-1:0]  VA;                      // VPN being translated
    logic [2:0]        Level;                   // Level of the table being read, 0 = leaf table
    logic [PPN_W-1:0]  Base;                    // PPN of the table being read
    logic [ASID_W-1:0] Asid;                    // ASID of the walk

    // ─── PTE fields (Priv §12.3.2, §12.4.1); RSW [9:8] is never read ───────────
    logic             Valid;
    logic             Readable;
    logic             Writable;
    logic             Executable;
    logic             User;
    logic             Global;
    logic             Accessed;
    logic             Dirty;
    logic [PPN_W-1:0] PhysPageNum;
    logic             Napot;                        // N, bit 63 (no Svnapot)
    logic [1:0]       Pbmt;                         // PBMT, bits 62:61 (no Svpbmt)
    logic [6:0]       Reserved;                     // Bits 60:54

    // Bits the walker never reads: page offsets, VA above the widest mode, RSW.
    // The name matches Verilator's default *unused* pattern (lower case); no lint waiver.
    logic unused_bits;

    if (DATA_WIDTH == 64)
    begin:gen_pte64
        always_comb
        begin
            Napot       = PtwReadData[63];
            Pbmt        = PtwReadData[62:61];
            Reserved    = PtwReadData[60:54];
            unused_bits = ^{VAddrI[63:57], VAddrI[11:0], VAddrD[63:57], VAddrD[11:0], PtwReadData[9:8]};
        end
    end:gen_pte64
    else
    begin:gen_pte32
        always_comb
        begin
            Napot       = 1'b0;
            Pbmt        = 2'b00;
            Reserved    = 7'b0;
            unused_bits = ^{VAddrI[11:0], VAddrD[11:0], PtwReadData[9:8]};
        end
    end:gen_pte32

    // ─── Virtual page number per level (Priv §12.3.1, §12.4.1), split once ────
    // VPN[i] is level i of the walked page number; ReqVPNI/ReqVPND are the VPN of each requester.
    logic [LEVELS-1:0][VPN_IDX_W-1:0] VPN;
    logic [LEVELS-1:0][VPN_IDX_W-1:0] ReqVPNI;
    logic [LEVELS-1:0][VPN_IDX_W-1:0] ReqVPND;

    always_comb
    begin
        VPN = VA;
        for (int l = 0; l < LEVELS; l++)
        begin
            ReqVPNI[l] = VAddrI[12 + l * VPN_IDX_W +: VPN_IDX_W];
            ReqVPND[l] = VAddrD[12 + l * VPN_IDX_W +: VPN_IDX_W];
        end
    end

    // ─── PTE evaluation (steps 3-5 and 7 of the translation process) ──────────
    logic                 Evaluate;
    logic                 Invalid;
    logic                 Pointer;
    logic                 Misaligned;
    logic                 Descend;
    logic                 Leaf;
    logic                 WalkFault;
    logic [VPN_IDX_W-1:0] VpnSeg;               // VPN[Level]
    logic [PPN_W-1:0]     SuperMask;            // Low Level*VPN_IDX_W PPN bits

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
        PhysPageNum = PtwReadData[PPN_W+9:10];

        VpnSeg     = '0;
        for (int l = 0; l < LEVELS; l++)
        begin
            if (l == int'(Level))
                VpnSeg = VPN[l];
        end
        SuperMask  = (PPN_W'(1) << (Level * VPN_IDX_W)) - PPN_W'(1);

        Evaluate   = (State == PTW_READ) && !PtwAddrFault && PtwReadDone;
        Invalid    = !Valid || (!Readable && Writable) || Napot || (Pbmt != 2'b00) || (Reserved != 7'b0);
        Pointer    = !Readable && !Executable;        // Non-leaf PTE (R=0, X=0)
        Misaligned = (PhysPageNum & SuperMask) != '0; // Misaligned superpage (Priv §12.3.2)
        Descend    = Evaluate && !Invalid && Pointer && (Level != 3'd0) && !(Dirty || Accessed || User);
        Leaf       = Evaluate && !Invalid && !Pointer && !Misaligned;
        WalkFault  = ((State == PTW_READ) && PtwAddrFault) || (Evaluate && !Descend && !Leaf);

        // ─── Outputs ───────────────────────────────────────────────────────────────
        PtwAddr     = {Base, VpnSeg, PTE_OFF_W'(0)};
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
                    if (ReqD)
                        VA <= ReqVPND;
                    else
                        VA <= ReqVPNI;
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
