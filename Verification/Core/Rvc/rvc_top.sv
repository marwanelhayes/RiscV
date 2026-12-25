`ifndef XLEN
    `define XLEN 32
`endif

`include "uvm_macros.svh"

// Used by the simulator as the top-level testbench.
module rvc_top;

    import uvm_pkg::*;
    import rvc_ref_pkg::*;

    localparam int XL = `XLEN;

    logic [15:0] Parcel;
    logic [31:0] Expanded;

    c_expander #(.DATA_WIDTH(XL)) DUT
    (
        .Parcel(Parcel),
        .Expanded(Expanded)
    );

    int       RowHits [rvc_row_e];
    int       Mismatches;
    int       Checked;
    logic [31:0] Expected;
    rvc_row_e Row;
    rvc_row_e Rr;
    logic [31:0] First [65536];

    covergroup cg_rvc_row with function sample(rvc_row_e r);
        cp_row: coverpoint int'(r)
        {
            bins row[] = {[0:int'(R_COUNT)-1]} with (rvc_row_applies(rvc_row_e'(item), XL));
        }
    endgroup

    covergroup cg_rvc_fields with function sample(rvc_row_e r, logic [31:0] w);
        cp_imm6: coverpoint w[31:20]
            iff (r inside {R_NOP, R_NOP_HINT, R_ADDI, R_ADDI_HINT, R_ADDIW, R_LI, R_LI_HINT, R_ANDI})
        {
            bins zero  = {12'h000};
            bins one[] = {12'h001, 12'h002, 12'h004, 12'h008, 12'h010};
            bins sign  = {12'hFE0};
            bins ones  = {12'hFFF};
        }
        cp_lui: coverpoint w[31:12] iff (r inside {R_LUI, R_LUI_HINT})
        {
            bins one[] = {20'h00001, 20'h00002, 20'h00004, 20'h00008, 20'h00010};
            bins sign  = {20'hFFFE0};
            bins ones  = {20'hFFFFF};
        }
        cp_shamt: coverpoint w[25:20]
            iff (r inside {R_SLLI, R_SLLI_HINT, R_SRLI, R_SRLI_HINT, R_SRAI, R_SRAI_HINT})
        {
            bins zero  = {0};
            bins one[] = {1, 2, 4, 8, 16, 32} with (item < XL);
            bins ones  = {XL - 1};
        }
        cp_addi4spn: coverpoint w[31:20] iff (r == R_ADDI4SPN)
        {
            bins one[] = {4, 8, 16, 32, 64, 128, 256, 512};
            bins ones  = {12'h3FC};
        }
        cp_addi16sp: coverpoint w[31:20] iff (r == R_ADDI16SP)
        {
            bins one[] = {16, 32, 64, 128, 256};
            bins sign  = {12'hE00};
            bins ones  = {12'hFF0};
        }
        cp_load_w: coverpoint w[31:20] iff (r inside {R_LW, R_FLW})
        {
            bins zero  = {0};
            bins one[] = {4, 8, 16, 32, 64};
            bins ones  = {12'h07C};
        }
        cp_store_w: coverpoint {w[31:25], w[11:7]} iff (r inside {R_SW, R_FSW})
        {
            bins zero  = {0};
            bins one[] = {4, 8, 16, 32, 64};
            bins ones  = {12'h07C};
        }
        cp_load_d: coverpoint w[31:20] iff (r inside {R_LD, R_FLD})
        {
            bins zero  = {0};
            bins one[] = {8, 16, 32, 64, 128};
            bins ones  = {12'h0F8};
        }
        cp_store_d: coverpoint {w[31:25], w[11:7]} iff (r inside {R_SD, R_FSD})
        {
            bins zero  = {0};
            bins one[] = {8, 16, 32, 64, 128};
            bins ones  = {12'h0F8};
        }
        cp_load_wsp: coverpoint w[31:20] iff (r inside {R_LWSP, R_FLWSP})
        {
            bins zero  = {0};
            bins one[] = {4, 8, 16, 32, 64, 128};
            bins ones  = {12'h0FC};
        }
        cp_store_wsp: coverpoint {w[31:25], w[11:7]} iff (r inside {R_SWSP, R_FSWSP})
        {
            bins zero  = {0};
            bins one[] = {4, 8, 16, 32, 64, 128};
            bins ones  = {12'h0FC};
        }
        cp_load_dsp: coverpoint w[31:20] iff (r inside {R_LDSP, R_FLDSP})
        {
            bins zero  = {0};
            bins one[] = {8, 16, 32, 64, 128, 256};
            bins ones  = {12'h1F8};
        }
        cp_store_dsp: coverpoint {w[31:25], w[11:7]} iff (r inside {R_SDSP, R_FSDSP})
        {
            bins zero  = {0};
            bins one[] = {8, 16, 32, 64, 128, 256};
            bins ones  = {12'h1F8};
        }
        cp_jump: coverpoint {w[31], w[19:12], w[20], w[30:21], 1'b0} iff (r inside {R_J, R_JAL})
        {
            bins zero  = {0};
            bins one[] = {2, 4, 8, 16, 32, 64, 128, 256, 512, 1024};
            bins sign  = {21'h1FF800};
            bins ones  = {21'h1FFFFE};
        }
        cp_branch: coverpoint {w[31], w[7], w[30:25], w[11:8], 1'b0} iff (r inside {R_BEQZ, R_BNEZ})
        {
            bins zero  = {0};
            bins one[] = {2, 4, 8, 16, 32, 64, 128};
            bins sign  = {13'h1F00};
            bins ones  = {13'h1FFE};
        }
        cp_rd: coverpoint w[11:7]
            iff (r inside {R_NOP_HINT, R_ADDI, R_ADDIW, R_LI, R_LI_HINT, R_LUI, R_LUI_HINT, R_SLLI, R_SLLI_HINT,
                           R_FLDSP, R_LWSP, R_FLWSP, R_LDSP, R_MV, R_MV_HINT, R_ADD, R_ADD_HINT})
        {
            bins x0       = {0};
            bins x1       = {1};
            bins x2       = {2};
            bins prime[]  = {[8:15]};
            bins other    = {[3:7], [16:31]};
        }
        cp_rs1: coverpoint w[19:15] iff (r inside {R_JR, R_JALR})
        {
            bins x1       = {1};
            bins x2       = {2};
            bins prime[]  = {[8:15]};
            bins other    = {[3:7], [16:31]};
        }
        cp_rs2: coverpoint w[24:20]
            iff (r inside {R_MV, R_MV_HINT, R_ADD, R_ADD_HINT, R_FSDSP, R_SWSP, R_FSWSP, R_SDSP})
        {
            bins x0       = {0};
            bins x1       = {1};
            bins x2       = {2};
            bins prime[]  = {[8:15]};
            bins other    = {[3:7], [16:31]};
        }
        cp_rdp: coverpoint w[11:7] iff (r inside {R_ADDI4SPN, R_FLD, R_LW, R_FLW, R_LD})
        {
            bins prime[] = {[8:15]};
        }
        cp_rs1p: coverpoint w[19:15]
            iff (r inside {R_FLD, R_LW, R_FLW, R_LD, R_FSD, R_SW, R_FSW, R_SD, R_SRLI, R_SRAI, R_ANDI, R_SUB,
                           R_XOR, R_OR, R_AND, R_SUBW, R_ADDW, R_BEQZ, R_BNEZ})
        {
            bins prime[] = {[8:15]};
        }
        cp_rs2p: coverpoint w[24:20]
            iff (r inside {R_FSD, R_SW, R_FSW, R_SD, R_SUB, R_XOR, R_OR, R_AND, R_SUBW, R_ADDW})
        {
            bins prime[] = {[8:15]};
        }
    endgroup

    cg_rvc_row    CovRow    = new();
    cg_rvc_fields CovFields = new();

    // Drives one parcel again and checks a known output, equal to the first result where the parcel is compressed.
    task automatic Replay(logic [15:0] P);
        Parcel = P;
        #1;
        if ($isunknown(Expanded) || (P[1:0] != 2'b11 && Expanded !== First[P]))
        begin
            Mismatches++;
            `uvm_error("RVC", $sformatf("parcel %04h replay: DUT %08h first %08h", P, Expanded, First[P]))
        end
    endtask

    // Replays all parcels, including those with low bits 11, in reverse order and in a shuffled order.
    task automatic ReverseSweep();
        for (int v = 65535; v >= 0; v--)
        begin
            Replay(16'(v));
        end
        for (int i = 0; i < 65536; i++)
        begin
            Replay(16'(i * 40503));
        end
        `uvm_info("DIRECTED", "DIRECTED rvc_reverse_sweep", UVM_LOW)
    endtask

    // Checks that no compressed parcel expands to MISC-MEM or to a SYSTEM instruction other than EBREAK.
    task automatic NoSystem();
        for (int v = 0; v < 65536; v++)
        begin
            if (v[1:0] != 2'b11
                && (First[v][6:0] == 7'b0001111 || (First[v][6:0] == 7'b1110011 && First[v] !== 32'h0010_0073)))
            begin
                Mismatches++;
                `uvm_error("RVC", $sformatf("parcel %04h expands to system or fence word %08h", v, First[v]))
            end
        end
        `uvm_info("DIRECTED", "DIRECTED rvc_no_system", UVM_LOW)
    endtask

    logic [31:0] Gnu [65536];

    // Compares every expansion with the table that GNU binutils produced, when the run gives one.
    task automatic GnuTable();
        string File;
        if (!$value$plusargs("RVC_GNU=%s", File))
        begin
            `uvm_info("RVC", "no GNU table given", UVM_LOW)
            return;
        end
        $readmemh(File, Gnu);
        for (int v = 0; v < 65536; v++)
        begin
            if (v[1:0] != 2'b11 && First[v] !== Gnu[v])
            begin
                Mismatches++;
                `uvm_error("RVC", $sformatf("parcel %04h: DUT %08h GNU %08h", v, First[v], Gnu[v]))
            end
        end
        `uvm_info("DIRECTED", "DIRECTED rvc_gnu_table", UVM_LOW)
    endtask

    // Expands every 16-bit compressed parcel and counts the rows hit and the mismatches.
    initial
    begin
        Mismatches = 0;
        Checked    = 0;
        for (int r = 0; r < int'(R_COUNT); r++)
        begin
            RowHits[rvc_row_e'(r)] = 0;
        end
        for (int v = 0; v < 65536; v++)
        begin
            if (v[1:0] == 2'b11)
            begin
                continue;
            end
            Parcel = 16'(v);
            #1;
            Expected = rvc_expand_row(Parcel, XL, Row);
            First[v] = Expanded;
            CovRow.sample(Row);
            CovFields.sample(Row, Expected);
            RowHits[Row]++;
            Checked++;
            if (Expanded !== Expected)
            begin
                Mismatches++;
                `uvm_error("RVC", $sformatf("parcel %04h (%s): DUT %08h expected %08h",
                                            Parcel, Row.name(), Expanded, Expected))
            end
        end
        for (int r = 0; r < int'(R_COUNT); r++)
        begin
            Rr = rvc_row_e'(r);
            if (rvc_row_applies(Rr, XL) && RowHits[Rr] < 1)
            begin
                `uvm_error("RVC", $sformatf("row %s never hit", Rr.name()))
            end
        end
        ReverseSweep();
        NoSystem();
        GnuTable();
        `uvm_info("RVC", $sformatf("XLEN=%0d checked=%0d mismatches=%0d (expect 49152 checked)",
                                   XL, Checked, Mismatches), UVM_LOW)
        if (Checked != 49152)
        begin
            `uvm_error("RVC", $sformatf("checked %0d parcels, expected 49152", Checked))
        end
        if (Mismatches == 0 && Checked == 49152)
        begin
            $display("RVC PASS");
        end
        else
        begin
            $display("RVC FAIL");
        end
        uvm_top.report_summarize();
        $finish;
    end

endmodule
