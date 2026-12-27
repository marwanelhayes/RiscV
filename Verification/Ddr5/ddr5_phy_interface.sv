// Instantiated in ddr5_top and ddr5_trace_top as phy_intf.
interface ddr5_phy_interface (input logic DfiClk, input logic rst);

    logic             DfiResetN;
    logic [3:0]       DfiCsN;
    logic [3:0][13:0] DfiCa;
    logic             DfiWrEn;
    logic [127:0]     DfiWrData;
    logic [15:0]      DfiWrMask;

    logic             DfiRdValid;
    logic [127:0]     DfiRdData;

    logic             TrainReq;
    logic             TrainStage;
    logic             TrainDone;

    int unsigned      RdDelay       = 4;
    bit               RdDelayRandom = 1'b0;
    int unsigned      TrainDelay [2] = '{20, 20};
    int unsigned      TrainFall [2]  = '{2, 2};
    bit               TrainHang [2]  = '{1'b0, 1'b0};
    int unsigned      RdWordGap     = 0;
    int unsigned      TrainLast     = 0;
    bit               StopClocks    = 1'b0;
    bit               GlitchAxi     = 1'b0;
    bit               GlitchApb     = 1'b0;
    bit               ApbOther      = 1'b0;
    bit               ShortInit     = 1'b1;

    clocking pck @(posedge DfiClk);
        default input #1step;
        input DfiResetN;
        input DfiCsN;
        input DfiCa;
        input DfiWrEn;
        input DfiWrData;
        input DfiWrMask;
        input DfiRdValid;
        input DfiRdData;
        input TrainReq;
        input TrainStage;
        input TrainDone;
    endclocking:pck

endinterface:ddr5_phy_interface
