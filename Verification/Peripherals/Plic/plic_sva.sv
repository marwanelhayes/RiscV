import uvm_pkg::*;

// Used by plic_top via bind plic.
module plic_sva
#(
    parameter int SOURCES = 31,
    parameter int PRIO_W  = 3,
    parameter int OFF_W   = 26
)
(
    input logic                clk,
    input logic                rst,
    input logic                PSel,
    input logic                PEnable,
    input logic                PWrite,
    input logic [OFF_W-1:0]    PAddr,
    input logic [31:0]         PWData,
    input logic [3:0]          PStrb,
    input logic [31:0]         PRData,
    input logic [SOURCES:1]    IrqSources,
    input logic                MExtIrq,
    input logic                SExtIrq,
    input logic [SOURCES:1]    Pending,
    input logic [SOURCES:1]    InFlight,
    input var logic [SOURCES:1] Enable    [2],
    input var logic [PRIO_W-1:0] Threshold [2],
    input var logic [PRIO_W-1:0] Prio      [1:SOURCES]
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);

    logic [SOURCES:1] Above [2];
    logic [SOURCES:1] Prio0;
    logic             EipM, EipS;
    logic [1:0]       ClaimRead;
    logic [1:0]       CompleteWrite;
    logic [4:0]       CompId;
    logic [OFF_W-1:0] ClaimAddr [2];

    // Derives the per-context priority, claim and complete strobes from the APB bus and state.
    always_comb
    begin
        for (int c = 0; c < 2; c++)
        begin
            Above[c] = '0;
            for (int id = 1; id <= SOURCES; id++)
            begin
                Above[c][id] = (Prio[id] > Threshold[c]);
            end
        end
        for (int id = 1; id <= SOURCES; id++)
        begin
            Prio0[id] = (Prio[id] == '0);
        end
        EipM = |(Pending & Enable[0] & Above[0]);
        EipS = |(Pending & Enable[1] & Above[1]);
        ClaimAddr[0] = OFF_W'(32'h200004);
        ClaimAddr[1] = OFF_W'(32'h201004);
        ClaimRead[0]     = PSel && PEnable && !PWrite && (PAddr == ClaimAddr[0]);
        ClaimRead[1]     = PSel && PEnable && !PWrite && (PAddr == ClaimAddr[1]);
        CompleteWrite[0] = PSel && PEnable && PWrite && (PStrb == 4'hF) && (PAddr == ClaimAddr[0]) && (PWData[31:5] == '0);
        CompleteWrite[1] = PSel && PEnable && PWrite && (PStrb == 4'hF) && (PAddr == ClaimAddr[1]) && (PWData[31:5] == '0);
        CompId = PWData[4:0];
    end

    // Checks that MExtIrq equals the machine-mode interrupt condition.
    a_eip_m: assert property (MExtIrq == EipM)
        else uvm_report_error("SVA_PLIC", "MExtIrq differs from exists pending & enable[0] & prio > threshold[0]");
    // Covers a cycle with MExtIrq high.
    a_eip_m_cover: cover property (MExtIrq == EipM && EipM);
    // Checks that SExtIrq equals the supervisor-mode interrupt condition.
    a_eip_s: assert property (SExtIrq == EipS)
        else uvm_report_error("SVA_PLIC", "SExtIrq differs from exists pending & enable[1] & prio > threshold[1]");
    // Covers a cycle with SExtIrq high.
    a_eip_s_cover: cover property (SExtIrq == EipS && EipS);
    // Covers a pending enabled source for context 0 that does not raise MExtIrq.
    c_eip_masked_m: cover property ((|(Pending & Enable[0])) && !EipM);
    // Covers a pending enabled source for context 1 that does not raise SExtIrq.
    c_eip_masked_s: cover property ((|(Pending & Enable[1])) && !EipS);
    // Covers both external interrupts high in one cycle.
    c_eip_both: cover property (EipM && EipS);

    // Checks that a claim returns only a pending, enabled source of priority above zero.
    property p_claim_value (int c);
        logic [4:0] id;
        (ClaimRead[c] && PRData != 0, id = PRData[4:0]) |-> Pending[id] && Enable[c][id] && !Prio0[id];
    endproperty
    // Checks that a context 0 claim returns a pending enabled source of priority above zero.
    a_claim_value_m: assert property (p_claim_value(0))
        else uvm_report_error("SVA_PLIC", "context 0 claim returned a source that is not pending, enabled and above priority 0");
    // Covers a context 0 claim with a non-zero return value.
    a_claim_value_m_cover: cover property (p_claim_value(0));
    // Checks that a context 1 claim returns a pending enabled source of priority above zero.
    a_claim_value_s: assert property (p_claim_value(1))
        else uvm_report_error("SVA_PLIC", "context 1 claim returned a source that is not pending, enabled and above priority 0");
    // Covers a context 1 claim with a non-zero return value.
    a_claim_value_s_cover: cover property (p_claim_value(1));

    // Checks that a claim clears the pending bit and sets the in-flight bit of its source.
    property p_claim_clears (int c);
        logic [4:0] id;
        (ClaimRead[c] && PRData != 0, id = PRData[4:0]) |=> !Pending[id] && InFlight[id];
    endproperty
    // Checks the pending and in-flight update of a context 0 claim.
    a_claim_clears_m: assert property (p_claim_clears(0))
        else uvm_report_error("SVA_PLIC", "context 0 claim did not clear pending / set in flight");
    // Covers a context 0 claim that returns a source.
    a_claim_clears_m_cover: cover property (p_claim_clears(0));
    // Checks the pending and in-flight update of a context 1 claim.
    a_claim_clears_s: assert property (p_claim_clears(1))
        else uvm_report_error("SVA_PLIC", "context 1 claim did not clear pending / set in flight");
    // Covers a context 1 claim that returns a source.
    a_claim_clears_s_cover: cover property (p_claim_clears(1));

    // Checks that a claim returning zero leaves the in-flight bits unchanged.
    a_claim_idle: assert property (((ClaimRead[0] || ClaimRead[1]) && (PRData == 0)) |=> (InFlight == $past(InFlight)))
        else uvm_report_error("SVA_PLIC", "a claim that returned 0 changed an in-flight bit");
    // Covers a claim returning zero.
    a_claim_idle_cover: cover property (((ClaimRead[0] || ClaimRead[1]) && (PRData == 0)) |=> (InFlight == $past(InFlight)));

    // Checks that an APB setup phase leaves the in-flight bits unchanged.
    a_setup_no_effect: assert property ((PSel && !PEnable) |=> (InFlight == $past(InFlight)))
        else uvm_report_error("SVA_PLIC", "in-flight bits changed after an APB setup phase (side effect outside the access phase)");
    // Covers a claim-address setup phase with no side effect.
    a_setup_no_effect_cover: cover property ((PSel && !PEnable && !PWrite && (PAddr == ClaimAddr[0] || PAddr == ClaimAddr[1])) |=> (InFlight == $past(InFlight)));

    // Checks that a source in flight does not pend again before its completion.
    a_inflight_blocks: assert property ((|(InFlight & ~Pending)) |=> ((Pending & $past(InFlight & ~Pending)) == '0))
        else uvm_report_error("SVA_PLIC", "a source in flight pended again before its complete");
    // Covers a source in flight that is blocked from pending again.
    a_inflight_blocks_cover: cover property ((|(InFlight & ~Pending & IrqSources)) |=> ((Pending & $past(InFlight & ~Pending)) == '0));

    logic [SOURCES:1] Claimed;
    // Derives the claimed source vector from the claim reads.
    always_comb
    begin
        Claimed = '0;
        for (int id = 1; id <= SOURCES; id++)
        begin
            Claimed[id] = (ClaimRead[0] || ClaimRead[1]) && (PRData == 32'(id));
        end
    end
    // Checks that each interrupt line not in flight and not claimed is pending on the next cycle.
    a_gateway: assert property (1 |=> (($past(IrqSources & ~InFlight & ~Claimed)) & ~Pending) == '0)
        else uvm_report_error("SVA_PLIC", "line high and not in flight but not pending next cycle");
    // Covers an interrupt line high while neither in flight nor pending.
    a_gateway_cover: cover property ((|(IrqSources & ~InFlight & ~Pending)) |=> (($past(IrqSources & ~InFlight & ~Claimed)) & ~Pending) == '0);

    // Checks that completing an enabled in-flight source clears its in-flight bit.
    property p_complete_clears (int c);
        logic [4:0] id;
        (CompleteWrite[c] && CompId != 0 && Enable[c][CompId] && InFlight[CompId], id = CompId) |=> !InFlight[id];
    endproperty
    // Checks the in-flight update of a context 0 complete of an enabled source.
    a_complete_clears_m: assert property (p_complete_clears(0))
        else uvm_report_error("SVA_PLIC", "context 0 complete of an enabled in-flight ID did not clear in flight");
    // Covers a context 0 complete of an enabled source.
    a_complete_clears_m_cover: cover property (p_complete_clears(0));
    // Checks the in-flight update of a context 1 complete of an enabled source.
    a_complete_clears_s: assert property (p_complete_clears(1))
        else uvm_report_error("SVA_PLIC", "context 1 complete of an enabled in-flight ID did not clear in flight");
    // Covers a context 1 complete of an enabled source.
    a_complete_clears_s_cover: cover property (p_complete_clears(1));

    // Checks that completing a source the context does not enable leaves it in flight.
    property p_complete_ignored (int c);
        logic [4:0] id;
        (CompleteWrite[c] && CompId != 0 && !Enable[c][CompId] && InFlight[CompId], id = CompId) |=> InFlight[id];
    endproperty
    // Checks that a context 0 complete of a not-enabled source keeps it in flight.
    a_complete_ignored_m: assert property (p_complete_ignored(0))
        else uvm_report_error("SVA_PLIC", "context 0 complete of a not-enabled ID released the source");
    // Covers a context 0 complete of a not-enabled source.
    a_complete_ignored_m_cover: cover property (p_complete_ignored(0));
    // Checks that a context 1 complete of a not-enabled source keeps it in flight.
    a_complete_ignored_s: assert property (p_complete_ignored(1))
        else uvm_report_error("SVA_PLIC", "context 1 complete of a not-enabled ID released the source");
    // Covers a context 1 complete of a not-enabled source.
    a_complete_ignored_s_cover: cover property (p_complete_ignored(1));

endmodule
