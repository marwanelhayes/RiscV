// =============================================================================
// rvc_top.sv
// -----------------------------------------------------------------------------
// Exhaustive self-checking top for c_expander: all 49152 parcels with
// Parcel[1:0] != 2'b11 at the compile-time XLEN, DUT versus rvc_ref_pkg.
// Every RVC listing row (Unpriv §27.8, Figures 3-5) must be hit at least once.
// =============================================================================
`ifndef XLEN
    `define XLEN 32
`endif

`include "uvm_macros.svh"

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
