import shared_pkg::*;
import pmp_item_pkg::*;

// Instantiated in pmp_top.
interface pmp_interface (input bit clk);

    logic [PMP_PA_W-1:0] PAddr;
    logic [1:0] ExtraGrains;
    logic IsFetch, IsStore;
    priv_mode_t Mode;
    logic [7:0] PmpCfg [PMP_ENTRIES];
    logic [PMP_ADDR_W-1:0] PmpAddr [PMP_ENTRIES];
    logic Allow;
    int Winner;
    bit Partial;
    bit MidOutside;

    // Drives all PMP inputs to their idle values.
    task initialize;
        PAddr = '0;
        ExtraGrains = 0;
        IsFetch = 0;
        IsStore = 0;
        Mode = MachineMode;
        PmpCfg = '{default:0};
        PmpAddr = '{default:0};
    endtask:initialize

    // Drives the PMP inputs from the item on the negative clock edge.
    task drv2intf (pmp_item drv);
        @(negedge clk);
        PAddr = drv.PAddr;
        ExtraGrains = drv.ExtraGrains;
        IsFetch = drv.IsFetch;
        IsStore = drv.IsStore;
        Mode = drv.Mode;
        PmpCfg = drv.PmpCfg;
        PmpAddr = drv.PmpAddr;
        @(posedge clk);
    endtask:drv2intf

    // Samples the PMP inputs and outputs into the monitor item on the positive clock edge.
    task intf2mon (pmp_item mon);
        @(posedge clk);
        mon.PAddr = PAddr;
        mon.ExtraGrains = ExtraGrains;
        mon.IsFetch = IsFetch;
        mon.IsStore = IsStore;
        mon.Mode = Mode;
        mon.PmpCfg = PmpCfg;
        mon.PmpAddr = PmpAddr;
        mon.Allow = Allow;
        mon.Winner = Winner;
        mon.Partial = Partial;
        mon.MidOutside = MidOutside;
    endtask:intf2mon

endinterface:pmp_interface
