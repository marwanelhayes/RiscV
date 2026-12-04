// =============================================================================
// pmp_interface.sv
// -----------------------------------------------------------------------------
// Drive each access on the falling edge and sample the settled combinational
// result on the rising edge.
// =============================================================================
import shared_pkg::*;
import pmp_item_pkg::*;

interface pmp_interface (input bit clk);

    logic [PMP_PA_W-1:0] PAddr;
    logic                Double, IsFetch, IsStore;
    priv_mode_t Mode;
    logic [7:0]            PmpCfg  [PMP_ENTRIES];
    logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
    logic                  Allow;
    int                    Winner;
    bit                    Partial;

    task initialize;
        PAddr = '0;
        Double = 0;
        IsFetch = 0;
        IsStore = 0;
        Mode = MachineMode;
        PmpCfg = '{default:0};
        PmpAddr = '{default:0};
    endtask:initialize

    task drv2intf (pmp_item drv);
        @(negedge clk);
        PAddr = drv.PAddr;
        Double = drv.Double;
        IsFetch = drv.IsFetch;
        IsStore = drv.IsStore;
        Mode = drv.Mode;
        PmpCfg = drv.PmpCfg;
        PmpAddr = drv.PmpAddr;
        @(posedge clk);
    endtask:drv2intf

    task intf2mon (pmp_item mon);
        @(posedge clk);
        mon.PAddr = PAddr;
        mon.Double = Double;
        mon.IsFetch = IsFetch;
        mon.IsStore = IsStore;
        mon.Mode = Mode;
        mon.PmpCfg = PmpCfg;
        mon.PmpAddr = PmpAddr;
        mon.Allow = Allow;
        mon.Winner = Winner;
        mon.Partial = Partial;
    endtask:intf2mon

endinterface:pmp_interface
