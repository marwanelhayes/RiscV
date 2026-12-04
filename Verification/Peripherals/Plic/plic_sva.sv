// =============================================================================
// plic_sva.sv
// -----------------------------------------------------------------------------
// PLIC assertions, bound inside the DUT (state signals by name):
//   bind plic plic_sva #(.SOURCES(SOURCES), .PRIO_W(PRIO_W), .OFF_W(OFF_W)) PlicSva (.*);
// Rules (PLIC spec ch. 5-9):
//   a_eip_m / a_eip_s   EIP[c] <=> exists id: pending & enable[c] & prio > threshold[c]
//   a_claim_value       a claim returns a pending source enabled for the context with priority > 0
//   a_claim_clears      the claimed source is not pending and is in flight next cycle
//   a_claim_idle        a claim with nothing claimable returns 0
//   a_setup_no_effect   the APB setup phase changes no in-flight bit (side effects only in access)
//   a_inflight_blocks   an in-flight, not pending source does not become pending
//   a_gateway           line high and not in flight: pending (or just claimed) next cycle
//   a_complete_clears   complete of an enabled ID clears its in-flight bit
//   a_complete_ignored  complete of an ID not enabled for the context changes nothing
// Each a_* has an a_*_cover that closes its non-vacuous case.
// =============================================================================
import uvm_pkg::*;

module plic_sva
#(
    parameter int SOURCES = 31,
    parameter int PRIO_W  = 3,
    parameter int OFF_W   = 26
)
(
    input logic                  clk,
    input logic                  rst,
    input logic                  PSel,
    input logic                  PEnable,
    input logic                  PWrite,
    input logic     [OFF_W-1:0]  PAddr,
    input logic     [31:0]       PWData,
    input logic     [3:0]        PStrb,
    input logic     [31:0]       PRData,
    input logic     [SOURCES:1]  IrqSources,
    input logic                  MExtIrq,
    input logic                  SExtIrq,
    input logic     [SOURCES:1]  Pending,
    input logic     [SOURCES:1]  InFlight,
    input var logic [SOURCES:1]  Enable     [2],
    input var logic [PRIO_W-1:0] Threshold  [2],
    input var logic [PRIO_W-1:0] Prio       [1:SOURCES]
);

    default clocking @(posedge clk);
    endclocking
    default disable iff ($sampled(rst) !== 1'b1);   // reset as the flops saw it at this edge

    // ─── Independent view of the bus and the state ────────────────────────────
    logic [SOURCES:1] Above         [2];            // priority above the context threshold
    logic [SOURCES:1] Prio0;                        // priority is 0 (never interrupts)
    logic             EipM, EipS;
    logic [1:0]       ClaimRead;                    // claim read of a context, access phase
    logic [1:0]       CompleteWrite;                // complete write of a context, access phase, full word
    logic [4:0]       CompId;
    logic [OFF_W-1:0] ClaimAddr     [2];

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

    // ─── Notification ─────────────────────────────────────────────────────────
    a_eip_m: assert property (MExtIrq == EipM)
        else uvm_report_error("SVA_PLIC", "MExtIrq differs from exists pending & enable[0] & prio > threshold[0]");
    a_eip_m_cover: cover property (MExtIrq == EipM && EipM);
    a_eip_s: assert property (SExtIrq == EipS)
        else uvm_report_error("SVA_PLIC", "SExtIrq differs from exists pending & enable[1] & prio > threshold[1]");
    a_eip_s_cover: cover property (SExtIrq == EipS && EipS);
    c_eip_masked_m: cover property ((|(Pending & Enable[0])) && !EipM);     // pending and enabled, held back by priority / threshold
    c_eip_masked_s: cover property ((|(Pending & Enable[1])) && !EipS);
    c_eip_both: cover property (EipM && EipS);

    // ─── Claim ────────────────────────────────────────────────────────────────
    property p_claim_value (int c);
        logic [4:0] id;
        (ClaimRead[c] && PRData != 0, id = PRData[4:0]) |-> Pending[id] && Enable[c][id] && !Prio0[id];
    endproperty
    a_claim_value_m: assert property (p_claim_value(0))
        else uvm_report_error("SVA_PLIC", "context 0 claim returned a source that is not pending, enabled and above priority 0");
    a_claim_value_m_cover: cover property (p_claim_value(0));
    a_claim_value_s: assert property (p_claim_value(1))
        else uvm_report_error("SVA_PLIC", "context 1 claim returned a source that is not pending, enabled and above priority 0");
    a_claim_value_s_cover: cover property (p_claim_value(1));

    property p_claim_clears (int c);
        logic [4:0] id;
        (ClaimRead[c] && PRData != 0, id = PRData[4:0]) |=> !Pending[id] && InFlight[id];
    endproperty
    a_claim_clears_m: assert property (p_claim_clears(0))
        else uvm_report_error("SVA_PLIC", "context 0 claim did not clear pending / set in flight");
    a_claim_clears_m_cover: cover property (p_claim_clears(0));
    a_claim_clears_s: assert property (p_claim_clears(1))
        else uvm_report_error("SVA_PLIC", "context 1 claim did not clear pending / set in flight");
    a_claim_clears_s_cover: cover property (p_claim_clears(1));

    a_claim_idle: assert property (((ClaimRead[0] || ClaimRead[1]) && (PRData == 0)) |=> (InFlight == $past(InFlight)))
        else uvm_report_error("SVA_PLIC", "a claim that returned 0 changed an in-flight bit");
    a_claim_idle_cover: cover property (((ClaimRead[0] || ClaimRead[1]) && (PRData == 0)) |=> (InFlight == $past(InFlight)));

    a_setup_no_effect: assert property ((PSel && !PEnable) |=> (InFlight == $past(InFlight)))
        else uvm_report_error("SVA_PLIC", "in-flight bits changed after an APB setup phase (side effect outside the access phase)");
    a_setup_no_effect_cover: cover property ((PSel && !PEnable && !PWrite && (PAddr == ClaimAddr[0] || PAddr == ClaimAddr[1])) |=> (InFlight == $past(InFlight)));

    // ─── Gateway ──────────────────────────────────────────────────────────────
    a_inflight_blocks: assert property ((|(InFlight & ~Pending)) |=> ((Pending & $past(InFlight & ~Pending)) == '0))
        else uvm_report_error("SVA_PLIC", "a source in flight pended again before its complete");
    a_inflight_blocks_cover: cover property ((|(InFlight & ~Pending & IrqSources)) |=> ((Pending & $past(InFlight & ~Pending)) == '0));

    // Source of a claim in this cycle as a vector
    logic [SOURCES:1] Claimed;
    always_comb
    begin
        Claimed = '0;
        for (int id = 1; id <= SOURCES; id++)
        begin
            Claimed[id] = (ClaimRead[0] || ClaimRead[1]) && (PRData == 32'(id));
        end
    end
    a_gateway: assert property (1 |=> (($past(IrqSources & ~InFlight & ~Claimed)) & ~Pending) == '0)
        else uvm_report_error("SVA_PLIC", "line high and not in flight but not pending next cycle");
    a_gateway_cover: cover property ((|(IrqSources & ~InFlight & ~Pending)) |=> (($past(IrqSources & ~InFlight & ~Claimed)) & ~Pending) == '0);

    // ─── Complete ─────────────────────────────────────────────────────────────
    property p_complete_clears (int c);
        logic [4:0] id;
        (CompleteWrite[c] && CompId != 0 && Enable[c][CompId] && InFlight[CompId], id = CompId) |=> !InFlight[id];
    endproperty
    a_complete_clears_m: assert property (p_complete_clears(0))
        else uvm_report_error("SVA_PLIC", "context 0 complete of an enabled in-flight ID did not clear in flight");
    a_complete_clears_m_cover: cover property (p_complete_clears(0));
    a_complete_clears_s: assert property (p_complete_clears(1))
        else uvm_report_error("SVA_PLIC", "context 1 complete of an enabled in-flight ID did not clear in flight");
    a_complete_clears_s_cover: cover property (p_complete_clears(1));

    property p_complete_ignored (int c);
        logic [4:0] id;
        (CompleteWrite[c] && CompId != 0 && !Enable[c][CompId] && InFlight[CompId], id = CompId) |=> InFlight[id];
    endproperty
    a_complete_ignored_m: assert property (p_complete_ignored(0))
        else uvm_report_error("SVA_PLIC", "context 0 complete of a not-enabled ID released the source");
    a_complete_ignored_m_cover: cover property (p_complete_ignored(0));
    a_complete_ignored_s: assert property (p_complete_ignored(1))
        else uvm_report_error("SVA_PLIC", "context 1 complete of a not-enabled ID released the source");
    a_complete_ignored_s_cover: cover property (p_complete_ignored(1));

endmodule
