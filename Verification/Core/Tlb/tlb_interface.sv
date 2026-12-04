// =============================================================================
// tlb_interface.sv
// -----------------------------------------------------------------------------
// TLB interface: DUT signals, clocking blocks, and the tasks used by the base
// driver/monitor (initialize, drv2intf, intf2mon). The coverage-only group
// (HitIdx ... FlushMissN) is tied from the DUT's internals by tlb_top and is
// never compared.
// =============================================================================
import shared_pkg::*;
import tlb_item_pkg::*;
interface tlb_interface
(
    input bit clk
);
    localparam CLK = (CLK_PERIOD/5.0);

    // ─── DUT inputs ───────────────────────────────────────────────────────────
    logic                        rst;
    logic [FINAL_DATA_WIDTH-1:0] VAddr;
    logic                        IsFetch;
    logic                        IsStore;
    priv_mode_t Mode;
    logic Sum;
    logic Mxr;
    vm_mode_t SatpMode;
    logic [MMU_ASID_W-1:0]       SatpAsid;
    logic                        RefillEn;
    logic [MMU_VPN_W-1:0]        RefillVPN;
    logic [MMU_PPN_W-1:0]        RefillPPN;
    logic [2:0]                  RefillLevel;
    logic [6:0]                  RefillFlags;
    logic [MMU_ASID_W-1:0]       RefillAsid;
    logic                        FlushEn;
    logic                        FlushAnyVA;
    logic                        FlushAnyAsid;
    logic [FINAL_DATA_WIDTH-1:0] FlushVA;
    logic [MMU_ASID_W-1:0]       FlushAsid;

    // ─── DUT outputs ──────────────────────────────────────────────────────────
    logic                TLBHit;
    logic [MMU_PA_W-1:0] PAddr;
    logic                PageFault;
    logic                VAFault;

    // ─── Coverage only ────────────────────────────────────────────────────────
    int         HitIdx;
    logic [5:0] HitFlags;
    logic [2:0] HitLevel;
    logic [1:0] VpnClass;
    logic [2:0] VpnLevel;
    logic       FlushHitG;
    logic       FlushMissG;
    logic       FlushHitN;
    logic       FlushMissN;

    // For the clocking block, directions are from the testbench's point of view
    clocking mck @(posedge clk);
        default input #1step output #CLK;

        output rst;
        output VAddr;
        output IsFetch;
        output IsStore;
        output Mode;
        output Sum;
        output Mxr;
        output SatpMode;
        output SatpAsid;
        output RefillEn;
        output RefillVPN;
        output RefillPPN;
        output RefillLevel;
        output RefillFlags;
        output RefillAsid;
        output FlushEn;
        output FlushAnyVA;
        output FlushAnyAsid;
        output FlushVA;
        output FlushAsid;

        input TLBHit;
        input PAddr;
        input PageFault;
        input VAFault;
        input HitIdx;
        input HitFlags;
        input HitLevel;
        input VpnClass;
        input VpnLevel;
        input FlushHitG;
        input FlushMissG;
        input FlushHitN;
        input FlushMissN;
    endclocking:mck

    clocking pck @(posedge clk);
        default input #1step;

        input rst;
        input VAddr;
        input IsFetch;
        input IsStore;
        input Mode;
        input Sum;
        input Mxr;
        input SatpMode;
        input SatpAsid;
        input RefillEn;
        input RefillVPN;
        input RefillPPN;
        input RefillLevel;
        input RefillFlags;
        input RefillAsid;
        input FlushEn;
        input FlushAnyVA;
        input FlushAnyAsid;
        input FlushVA;
        input FlushAsid;
        input TLBHit;
        input PAddr;
        input PageFault;
        input VAFault;
        input HitIdx;
        input HitFlags;
        input HitLevel;
        input VpnClass;
        input VpnLevel;
        input FlushHitG;
        input FlushMissG;
        input FlushHitN;
        input FlushMissN;
    endclocking:pck

    // Reset for five cycles, then release
    task initialize;
        rst = 0;
        VAddr = 0;
        IsFetch = 0;
        IsStore = 0;
        Mode = SupervisorMode;
        Sum = 0;
        Mxr = 0;
        SatpMode = Bare;
        SatpAsid = 0;
        RefillEn = 0;
        RefillVPN = 0;
        RefillPPN = 0;
        RefillLevel = 0;
        RefillFlags = 0;
        RefillAsid = 0;
        FlushEn = 0;
        FlushAnyVA = 0;
        FlushAnyAsid = 0;
        FlushVA = 0;
        FlushAsid = 0;
        repeat(5)
        begin
            @(mck);
        end
        rst = 1;
    endtask:initialize

    task drv2intf (tlb_item drv);
        @(mck);
        mck.rst <= drv.rst;
        mck.VAddr <= drv.VAddr;
        mck.IsFetch <= drv.IsFetch;
        mck.IsStore <= drv.IsStore;
        mck.Mode <= drv.Mode;
        mck.Sum <= drv.Sum;
        mck.Mxr <= drv.Mxr;
        mck.SatpMode <= drv.SatpMode;
        mck.SatpAsid <= drv.SatpAsid;
        mck.RefillEn <= drv.RefillEn;
        mck.RefillVPN <= drv.RefillVPN;
        mck.RefillPPN <= drv.RefillPPN;
        mck.RefillLevel <= drv.RefillLevel;
        mck.RefillFlags <= drv.RefillFlags;
        mck.RefillAsid <= drv.RefillAsid;
        mck.FlushEn <= drv.FlushEn;
        mck.FlushAnyVA <= drv.FlushAnyVA;
        mck.FlushAnyAsid <= drv.FlushAnyAsid;
        mck.FlushVA <= drv.FlushVA;
        mck.FlushAsid <= drv.FlushAsid;
    endtask:drv2intf

    task intf2mon (tlb_item mon);
        @(pck);
        mon.rst = pck.rst;
        mon.VAddr = pck.VAddr;
        mon.IsFetch = pck.IsFetch;
        mon.IsStore = pck.IsStore;
        mon.Mode = pck.Mode;
        mon.Sum = pck.Sum;
        mon.Mxr = pck.Mxr;
        mon.SatpMode = pck.SatpMode;
        mon.SatpAsid = pck.SatpAsid;
        mon.RefillEn = pck.RefillEn;
        mon.RefillVPN = pck.RefillVPN;
        mon.RefillPPN = pck.RefillPPN;
        mon.RefillLevel = pck.RefillLevel;
        mon.RefillFlags = pck.RefillFlags;
        mon.RefillAsid = pck.RefillAsid;
        mon.FlushEn = pck.FlushEn;
        mon.FlushAnyVA = pck.FlushAnyVA;
        mon.FlushAnyAsid = pck.FlushAnyAsid;
        mon.FlushVA = pck.FlushVA;
        mon.FlushAsid = pck.FlushAsid;
        mon.TLBHit = pck.TLBHit;
        mon.PAddr = pck.PAddr;
        mon.PageFault = pck.PageFault;
        mon.VAFault = pck.VAFault;
        mon.HitIdx = pck.HitIdx;
        mon.HitFlags = pck.HitFlags;
        mon.HitLevel = pck.HitLevel;
        mon.VpnClass = pck.VpnClass;
        mon.VpnLevel = pck.VpnLevel;
        mon.FlushHitG = pck.FlushHitG;
        mon.FlushMissG = pck.FlushMissG;
        mon.FlushHitN = pck.FlushHitN;
        mon.FlushMissN = pck.FlushMissN;
    endtask:intf2mon

    modport RISC (clocking pck);
endinterface: tlb_interface
