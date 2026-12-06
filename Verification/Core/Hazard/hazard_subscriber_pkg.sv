// =============================================================================
// hazard_subscriber_pkg.sv
// -----------------------------------------------------------------------------
// Hazard unit functional coverage: one covergroup sampled on every monitored item.
//
// See Verification/COVERAGE_README.md for the bins and their rationale.
// =============================================================================
package hazard_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import hazard_item_pkg::*;
    import shared_pkg::*;

    class hazard_subscriber extends uvm_subscriber #(hazard_item);

        `uvm_component_utils(hazard_subscriber)


        hazard_item sub_item;
        logic [2:0] fp_src_match;

        // ── Functional coverage model ────────────────────────────────────────
        // Hazard unit is purely combinational (no reset field), so every
        // transaction is sampled. Covers the forwarding selects (3 integer /
        // 3 floating encodings), the stall/flush outputs and the control inputs
        // that drive them.
        covergroup cvr_grp();

            // Integer forwarding selects: 000 none, 001 WB, 010 MEM. FP->integer
            // results ride ALUOutM, so there is no separate FPU forward source.
            ForwardAE_cg: coverpoint sub_item.ForwardAE
            {
                bins none   = {3'b000};
                bins wb     = {3'b001};
                bins mem    = {3'b010};
            }
            ForwardBE_cg: coverpoint sub_item.ForwardBE
            {
                bins none   = {3'b000};
                bins wb     = {3'b001};
                bins mem    = {3'b010};
            }

            // Floating forwarding selects: 00 none, 01 WB, 10 MEM.
            ForwardFloatingAE_cg: coverpoint sub_item.ForwardFloatingAE
            {
                bins none = {2'b00};
                bins wb   = {2'b01};
                bins mem  = {2'b10};
            }
            ForwardFloatingBE_cg: coverpoint sub_item.ForwardFloatingBE
            {
                bins none = {2'b00};
                bins wb   = {2'b01};
                bins mem  = {2'b10};
            }

            // Floating forwarding select of rs3 (FMA third operand): 00 none, 01 WB, 10 MEM.
            ForwardFloatingCE_cg: coverpoint sub_item.ForwardFloatingCE
            {
                bins none = {2'b00};
                bins wb   = {2'b01};
                bins mem  = {2'b10};
            }

            // FLW in EX / FP reader in D, and which decode source (if any) names the FLW
            // destination: one bin per single match, multi for several. f0 is a real register.
            FpLoadE_cg:  coverpoint sub_item.FpLoadE  { bins lo = {0}; bins hi = {1}; }
            FpReadsD_cg: coverpoint sub_item.FpReadsD { bins lo = {0}; bins hi = {1}; }
            FpLoadSrc_cg: coverpoint fp_src_match
            {
                bins none  = {3'b000};
                bins rs1   = {3'b001};
                bins rs2   = {3'b010};
                bins rs3   = {3'b100};
                bins multi = {3'b011, 3'b101, 3'b110, 3'b111};
            }

            // Stall / flush outputs.
            StallD_cg: coverpoint sub_item.StallD { bins lo = {0}; bins hi = {1}; }
            StallF_cg: coverpoint sub_item.StallF { bins lo = {0}; bins hi = {1}; }
            FlushE_cg: coverpoint sub_item.FlushE { bins lo = {0}; bins hi = {1}; }
            FlushD_cg: coverpoint sub_item.FlushD { bins lo = {0}; bins hi = {1}; }
            StallE_cg: coverpoint sub_item.StallE { bins lo = {0}; bins hi = {1}; }
            StallM_cg: coverpoint sub_item.StallM { bins lo = {0}; bins hi = {1}; }
            StallW_cg: coverpoint sub_item.StallW { bins lo = {0}; bins hi = {1}; }
            FlushM_cg: coverpoint sub_item.FlushM { bins lo = {0}; bins hi = {1}; }
            FlushW_cg: coverpoint sub_item.FlushW { bins lo = {0}; bins hi = {1}; }

            // Control inputs driving the hazard logic.
            RegWriteM_cg: coverpoint sub_item.RegWriteM       { bins lo = {0}; bins hi = {1}; }
            RegWriteW_cg: coverpoint sub_item.RegWriteW       { bins lo = {0}; bins hi = {1}; }
            FPURegWriteM_cg: coverpoint sub_item.FPURegWriteM { bins lo = {0}; bins hi = {1}; }
            FPURegWriteW_cg: coverpoint sub_item.FPURegWriteW { bins lo = {0}; bins hi = {1}; }
            PCSrcE_cg: coverpoint sub_item.PCSrcE             { bins lo = {0}; bins hi = {1}; }
            TrapIsSet_cg: coverpoint sub_item.TrapIsSet       { bins lo = {0}; bins hi = {1}; }
            TrapTakenM_cg: coverpoint sub_item.TrapTakenM       { bins lo = {0}; bins hi = {1}; }
            SerializeM_cg: coverpoint sub_item.SerializeM       { bins lo = {0}; bins hi = {1}; }
            FPUValidE_cg: coverpoint sub_item.FPUValidE       { bins lo = {0}; bins hi = {1}; }
            FPUDoneE_cg: coverpoint sub_item.FPUDoneE         { bins lo = {0}; bins hi = {1}; }
            ICacheHit_cg: coverpoint sub_item.ICacheHit       { bins lo = {0}; bins hi = {1}; }
            DCacheHit_cg: coverpoint sub_item.DCacheHit       { bins lo = {0}; bins hi = {1}; }
            WfiStallE_cg: coverpoint sub_item.WfiStallE       { bins lo = {0}; bins hi = {1}; }
            PTWBusy_cg: coverpoint sub_item.PTWBusy           { bins lo = {0}; bins hi = {1}; }
            ITLBWaitF_cg: coverpoint sub_item.ITLBWaitF       { bins lo = {0}; bins hi = {1}; }

            SelectorE_cg: coverpoint sub_item.SelectorE
            {
                bins alu = {ALUToReg};
                bins mem = {MemToReg};
                bins pc  = {PCToReg};
                bins csr = {CSRToReg};
            }
            // ── Crosses ──
            // FpLoadStall: FLW in E x FP reader in D x matching source; hold F/D only on the hit bins.
            FpLoadStall_cx:           cross FpLoadE_cg, FpReadsD_cg, FpLoadSrc_cg;
            // Forwarding rs3 source of an FMA x who produces it.
            ForwardC_x_FPURegWrite_cx: cross ForwardFloatingCE_cg, FPURegWriteM_cg, FPURegWriteW_cg
            {
                // A forward needs a writer in that stage.
                illegal_bins mem_without_writer = binsof(ForwardFloatingCE_cg.mem) && binsof(FPURegWriteM_cg.lo);
                illegal_bins wb_without_writer  = binsof(ForwardFloatingCE_cg.wb)  && binsof(FPURegWriteW_cg.lo);
            }
            RegWriteM_x_RegWriteW_cx: cross RegWriteM_cg, RegWriteW_cg;
            // FPU wait vs cache freeze: decides between bubbling M and freezing it.
            FPUWait_x_DCacheHit_cx:   cross FPUValidE_cg, FPUDoneE_cg, DCacheHit_cg;
            ForwardA_x_ForwardB_cx:   cross ForwardAE_cg, ForwardBE_cg;
            // WFI wait vs cache freeze: bubble M or freeze it.
            WfiStall_x_DCacheHit_cx:  cross WfiStallE_cg, DCacheHit_cg;
            // I-walk wait vs walk freeze: hold F/D with a bubble, or freeze everything.
            ITLBWait_x_PTWBusy_cx:    cross ITLBWaitF_cg, PTWBusy_cg;
            // Load-use bubble vs freeze, and trap squash vs FPU bubble into M.
            StallD_x_StallE_cx:       cross StallD_cg, StallE_cg
            {
                // Holding EX always holds the older stages too.
                ignore_bins e_without_d = binsof(StallD_cg.lo) && binsof(StallE_cg.hi);
            }
            FlushM_x_StallM_cx:       cross FlushM_cg, StallM_cg
            {
                // A freeze holds M and prevents M from committing a redirect.
                ignore_bins flush_frozen = binsof(FlushM_cg.hi) && binsof(StallM_cg.hi);
            }

        endgroup:cvr_grp

        function new (string name = "hazard_subscriber", uvm_component parent = null);
            super.new(name,parent);
            cvr_grp = new();
        endfunction

        virtual function void write (T t);
            sub_item = t;
            fp_src_match = {t.RdFE == t.Rs3FD, t.RdFE == t.Rs2FD, t.RdFE == t.Rs1FD};
            cvr_grp.sample();
        endfunction

    endclass:hazard_subscriber

endpackage: hazard_subscriber_pkg
