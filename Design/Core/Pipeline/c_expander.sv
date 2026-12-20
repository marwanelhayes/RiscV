// Instantiated in fetch_stage as Expander and in rvc_top as DUT.
module c_expander
#(
    parameter int DATA_WIDTH  = 32,
    parameter int INSTR_W = 32
)
(
    input  logic [15:0]            Parcel,

    output logic [INSTR_W-1:0] Expanded
);

    localparam bit IS_RV64 = (DATA_WIDTH == 64);

    typedef enum logic [1:0] {
        C0 = 2'b00,
        C1 = 2'b01,
        C2 = 2'b10,
        C3 = 2'b11
    } quadrant_t;

    logic [1:0]  Quadrant;
    logic [2:0]  Funct3;
    logic        Bit12;
    logic [1:0]  Funct2;
    logic [1:0]  Funct2Lo;
    logic [4:0]  RdRs1;
    logic [4:0]  Rs2;
    logic [4:0]  RdP;
    logic [4:0]  Rs1P;
    logic [5:0]  Shamt;
    logic [11:0] ImmI;
    logic [11:0] Nzuimm4spn;
    logic [11:0] Nzimm16sp;
    logic [19:0] NzimmLui;
    logic [11:0] UimmW;
    logic [11:0] UimmD;
    logic [11:0] UimmLwsp;
    logic [11:0] UimmLdsp;
    logic [11:0] UimmSwsp;
    logic [11:0] UimmSdsp;
    logic [20:1] JImm;
    logic [12:1] BImm;

    // Splits the compressed parcel into its register, immediate and funct fields.
    always_comb
    begin
        Quadrant   = Parcel[1:0];
        Funct3     = Parcel[15:13];
        Bit12      = Parcel[12];
        Funct2     = Parcel[11:10];
        Funct2Lo   = Parcel[6:5];
        RdRs1      = Parcel[11:7];
        Rs2        = Parcel[6:2];
        RdP        = {2'b01, Parcel[4:2]};
        Rs1P       = {2'b01, Parcel[9:7]};
        Shamt      = {Parcel[12], Parcel[6:2]};
        ImmI       = {{7{Parcel[12]}}, Parcel[6:2]};
        Nzuimm4spn = {2'b00, Parcel[10:7], Parcel[12:11], Parcel[5], Parcel[6], 2'b00};
        Nzimm16sp  = {{3{Parcel[12]}}, Parcel[4:3], Parcel[5], Parcel[2], Parcel[6], 4'b0000};
        NzimmLui   = {{15{Parcel[12]}}, Parcel[6:2]};
        UimmW      = {5'b00000, Parcel[5], Parcel[12:10], Parcel[6], 2'b00};
        UimmD      = {4'b0000, Parcel[6:5], Parcel[12:10], 3'b000};
        UimmLwsp   = {4'b0000, Parcel[3:2], Parcel[12], Parcel[6:4], 2'b00};
        UimmLdsp   = {3'b000, Parcel[4:2], Parcel[12], Parcel[6:5], 3'b000};
        UimmSwsp   = {4'b0000, Parcel[8:7], Parcel[12:9], 2'b00};
        UimmSdsp   = {3'b000, Parcel[9:7], Parcel[12:10], 3'b000};
        JImm       = {{9{Parcel[12]}}, Parcel[12], Parcel[8], Parcel[10:9], Parcel[6],
                      Parcel[7], Parcel[2], Parcel[11], Parcel[5:3]};
        BImm       = {{4{Parcel[12]}}, Parcel[12], Parcel[6:5], Parcel[2], Parcel[11:10],
                      Parcel[4:3]};
    end

    // Expands the compressed parcel to the 32-bit instruction of its quadrant, leaving zero for an illegal or reserved encoding.
    always_comb
    begin
        Expanded = 32'h0000_0000;

        // Selects the expansion by quadrant C0, C1 or C2.
        case (quadrant_t'(Quadrant))
            C0:
            begin
                // Expands the C0 quadrant loads, stores and ADDI4SPN by funct3.
                case (Funct3)
                    3'b000:
                    begin
                        if (Nzuimm4spn != 12'h000)
                        begin
                            Expanded = {Nzuimm4spn, 5'd2, 3'b000, RdP, 7'h13};
                        end
                    end
                    3'b010:
                    begin
                        Expanded = {UimmW, Rs1P, 3'b010, RdP, 7'h03};
                    end
                    3'b011:
                    begin
                        if (IS_RV64)
                        begin
                            Expanded = {UimmD, Rs1P, 3'b011, RdP, 7'h03};
                        end
                        else
                        begin
                            Expanded = {UimmW, Rs1P, 3'b010, RdP, 7'h07};
                        end
                    end
                    3'b110:
                    begin
                        Expanded = {UimmW[11:5], RdP, Rs1P, 3'b010, UimmW[4:0], 7'h23};
                    end
                    3'b111:
                    begin
                        if (IS_RV64)
                        begin
                            Expanded = {UimmD[11:5], RdP, Rs1P, 3'b011, UimmD[4:0], 7'h23};
                        end
                        else
                        begin
                            Expanded = {UimmW[11:5], RdP, Rs1P, 3'b010, UimmW[4:0], 7'h27};
                        end
                    end
                    3'b001:
                    begin
                        Expanded = {UimmD, Rs1P, 3'b011, RdP, 7'h07};
                    end
                    3'b101:
                    begin
                        Expanded = {UimmD[11:5], RdP, Rs1P, 3'b011, UimmD[4:0], 7'h27};
                    end
                    default:
                    begin
                        Expanded = 32'h0000_0000;
                    end
                endcase
            end

            C1:
            begin
                // Expands the C1 quadrant immediates, jumps, LUI, branches and ALU operations by funct3.
                case (Funct3)
                    3'b000:
                    begin
                        Expanded = {ImmI, RdRs1, 3'b000, RdRs1, 7'h13};
                    end
                    3'b001:
                    begin
                        if (IS_RV64)
                        begin
                            if (RdRs1 != 5'd0)
                            begin
                                Expanded = {ImmI, RdRs1, 3'b000, RdRs1, 7'h1B};
                            end
                        end
                        else
                        begin
                            Expanded = {JImm[20], JImm[10:1], JImm[11], JImm[19:12], 5'd1, 7'h6F};
                        end
                    end
                    3'b010:
                    begin
                        Expanded = {ImmI, 5'd0, 3'b000, RdRs1, 7'h13};
                    end
                    3'b011:
                    begin
                        if (RdRs1 == 5'd2)
                        begin
                            if (Nzimm16sp != 12'h000)
                            begin
                                Expanded = {Nzimm16sp, 5'd2, 3'b000, 5'd2, 7'h13};
                            end
                        end
                        else
                        begin
                            if (NzimmLui != 20'h00000)
                            begin
                                Expanded = {NzimmLui, RdRs1, 7'h37};
                            end
                        end
                    end
                    3'b100:
                    begin
                        // Expands C.SRLI, C.SRAI, C.ANDI and the register ALU operations by funct2.
                        case (Funct2)
                            2'b00:
                            begin
                                if (IS_RV64 || !Shamt[5])
                                begin
                                    Expanded = {6'b000000, Shamt, Rs1P, 3'b101, Rs1P, 7'h13};
                                end
                            end
                            2'b01:
                            begin
                                if (IS_RV64 || !Shamt[5])
                                begin
                                    Expanded = {6'b010000, Shamt, Rs1P, 3'b101, Rs1P, 7'h13};
                                end
                            end
                            2'b10:
                            begin
                                Expanded = {ImmI, Rs1P, 3'b111, Rs1P, 7'h13};
                            end
                            default:
                            begin
                                // Expands C.SUB, C.XOR, C.OR, C.AND and their word forms by bit 12 and funct2.
                                case ({Bit12, Funct2Lo})
                                    3'b000:
                                    begin
                                        Expanded = {7'b0100000, RdP, Rs1P, 3'b000, Rs1P, 7'h33};
                                    end
                                    3'b001:
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b100, Rs1P, 7'h33};
                                    end
                                    3'b010:
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b110, Rs1P, 7'h33};
                                    end
                                    3'b011:
                                    begin
                                        Expanded = {7'b0000000, RdP, Rs1P, 3'b111, Rs1P, 7'h33};
                                    end
                                    3'b100:
                                    begin
                                        if (IS_RV64)
                                        begin
                                            Expanded = {7'b0100000, RdP, Rs1P, 3'b000, Rs1P, 7'h3B};
                                        end
                                    end
                                    3'b101:
                                    begin
                                        if (IS_RV64)
                                        begin
                                            Expanded = {7'b0000000, RdP, Rs1P, 3'b000, Rs1P, 7'h3B};
                                        end
                                    end
                                    default:
                                    begin
                                        Expanded = 32'h0000_0000;
                                    end
                                endcase
                            end
                        endcase
                    end
                    3'b101:
                    begin
                        Expanded = {JImm[20], JImm[10:1], JImm[11], JImm[19:12], 5'd0, 7'h6F};
                    end
                    3'b110:
                    begin
                        Expanded = {BImm[12], BImm[10:5], 5'd0, Rs1P, 3'b000, BImm[4:1], BImm[11], 7'h63};
                    end
                    default:
                    begin
                        Expanded = {BImm[12], BImm[10:5], 5'd0, Rs1P, 3'b001, BImm[4:1], BImm[11], 7'h63};
                    end
                endcase
            end

            C2:
            begin
                // Expands the C2 quadrant shift, stack loads and stores, jumps and ADD by funct3.
                case (Funct3)
                    3'b000:
                    begin
                        if (IS_RV64 || !Shamt[5])
                        begin
                            Expanded = {6'b000000, Shamt, RdRs1, 3'b001, RdRs1, 7'h13};
                        end
                    end
                    3'b010:
                    begin
                        if (RdRs1 != 5'd0)
                        begin
                            Expanded = {UimmLwsp, 5'd2, 3'b010, RdRs1, 7'h03};
                        end
                    end
                    3'b011:
                    begin
                        if (IS_RV64)
                        begin
                            if (RdRs1 != 5'd0)
                            begin
                                Expanded = {UimmLdsp, 5'd2, 3'b011, RdRs1, 7'h03};
                            end
                        end
                        else
                        begin
                            Expanded = {UimmLwsp, 5'd2, 3'b010, RdRs1, 7'h07};
                        end
                    end
                    3'b100:
                    begin
                        if (!Bit12)
                        begin
                            if (Rs2 == 5'd0)
                            begin
                                if (RdRs1 != 5'd0)
                                begin
                                    Expanded = {12'h000, RdRs1, 3'b000, 5'd0, 7'h67};
                                end
                            end
                            else
                            begin
                                Expanded = {7'b0000000, Rs2, 5'd0, 3'b000, RdRs1, 7'h33};
                            end
                        end
                        else
                        begin
                            if (Rs2 != 5'd0)
                            begin
                                Expanded = {7'b0000000, Rs2, RdRs1, 3'b000, RdRs1, 7'h33};
                            end
                            else if (RdRs1 == 5'd0)
                            begin
                                Expanded = 32'h0010_0073;
                            end
                            else
                            begin
                                Expanded = {12'h000, RdRs1, 3'b000, 5'd1, 7'h67};
                            end
                        end
                    end
                    3'b110:
                    begin
                        Expanded = {UimmSwsp[11:5], Rs2, 5'd2, 3'b010, UimmSwsp[4:0], 7'h23};
                    end
                    3'b111:
                    begin
                        if (IS_RV64)
                        begin
                            Expanded = {UimmSdsp[11:5], Rs2, 5'd2, 3'b011, UimmSdsp[4:0], 7'h23};
                        end
                        else
                        begin
                            Expanded = {UimmSwsp[11:5], Rs2, 5'd2, 3'b010, UimmSwsp[4:0], 7'h27};
                        end
                    end
                    3'b001:
                    begin
                        Expanded = {UimmLdsp, 5'd2, 3'b011, RdRs1, 7'h07};
                    end
                    3'b101:
                    begin
                        Expanded = {UimmSdsp[11:5], Rs2, 5'd2, 3'b011, UimmSdsp[4:0], 7'h27};
                    end
                    default: ;
                endcase
            end

            default:
            begin
                Expanded = 32'h0000_0000;
            end
        endcase
    end

endmodule
