// Used by the modules of the DDR5 controller.
package ddr5_pkg;

    typedef enum logic [2:0] {
        CMD_DES = 3'd0,
        CMD_ACT = 3'd1,
        CMD_RD  = 3'd2,
        CMD_WR  = 3'd3,
        CMD_REF = 3'd4,
        CMD_MRW = 3'd5,
        CMD_MPC = 3'd6,
        CMD_NOP = 3'd7
    } cmd_e;

    typedef struct packed {
        cmd_e        Cmd;
        logic [1:0]  BankGroup;
        logic [1:0]  Bank;
        logic [15:0] Row;
        logic [5:0]  Column;
        logic        Partial;
        logic [7:0]  MrAddr;
        logic [7:0]  Op;
    } cmd_t;

    typedef struct packed {
        logic [20:0] TInit1;
        logic [20:0] TInit3;
        logic [20:0] TInit4;
        logic [8:0]  TXpr;
        logic [4:0]  TMrw;
        logic [4:0]  TMrd;
        logic [8:0]  TZqCal;
        logic [4:0]  TZqLat;
        logic [8:0]  TDllk;
        logic [5:0]  TRcd;
        logic [5:0]  TRc;
        logic [5:0]  TRdA;
        logic [5:0]  TWrA;
        logic [5:0]  TWtrL;
        logic [5:0]  TWtrS;
        logic [8:0]  TRfc1;
        logic [11:0] TRefi;
    } timing_t;

    typedef struct packed {
        logic         Write;
        logic [25:0]  Block;
        logic [31:0]  Strb;
        logic [255:0] Data;
    } req_t;

endpackage
