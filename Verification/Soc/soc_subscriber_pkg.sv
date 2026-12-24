// Used by soc_env_pkg.
package soc_subscriber_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import soc_item_pkg::*;

    // Used by soc_env as the integration coverage; the device registers are covered by the device environments.
    class soc_subscriber extends uvm_subscriber #(soc_item);

        `uvm_component_utils(soc_subscriber)

        soc_item     sub_item;
        soc_region_t data_region, fetch_region;
        logic [63:0] offset, last_offset;
        bit          access_fault, page_fault;
        int          pclk_div;

        covergroup fetch_cg ();
            Region_cg: coverpoint fetch_region { bins region[] = {R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_DRAM, R_IO_HOLE, R_OUTSIDE}; }
            Fault_cg: coverpoint access_fault { bins ok = {0}; bins fault = {1}; }
            Mode_cg: coverpoint sub_item.Priv { bins mode[] = {MachineMode, SupervisorMode, UserMode}; }
            RegionFault_cg: cross Region_cg, Fault_cg
            {
                ignore_bins memory = binsof(Region_cg) intersect {R_ROM, R_DRAM} && binsof(Fault_cg.fault);
                ignore_bins device = !binsof(Region_cg) intersect {R_ROM, R_DRAM} && binsof(Fault_cg.ok);
            }
        endgroup:fetch_cg

        covergroup data_cg ();
            Region_cg: coverpoint data_region { bins region[] = {R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_DRAM, R_IO_HOLE, R_OUTSIDE}; }
            Access_cg: coverpoint sub_item.Access { bins access[] = {A_LOAD, A_STORE, A_AMO, A_LR, A_SC}; }
            Fault_cg: coverpoint access_fault { bins ok = {0}; bins fault = {1}; }
            Mode_cg: coverpoint sub_item.DataMode { bins mode[] = {MachineMode, SupervisorMode, UserMode}; }
            Size_cg: coverpoint sub_item.Size { bins size[] = {1, 2, 4}; bins double = {8}; ignore_bins no_double = {8} iff (FINAL_DATA_WIDTH == 32); }
            RegionAccess_cg: cross Region_cg, Access_cg;
            RegionMode_cg: cross Region_cg, Mode_cg;
            MemoryFault_cg: cross Access_cg, Fault_cg iff (data_region == R_DRAM);
        endgroup:data_cg

        covergroup edge_cg ();
            Region_cg: coverpoint data_region { bins region[] = {R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_DRAM}; }
            Edge_cg: coverpoint {offset == 0, offset + 64'(sub_item.Size) - 1 == last_offset} { bins first = {2'b10}; bins last = {2'b01}; bins inner = {2'b00}; }
            RegionEdge_cg: cross Region_cg, Edge_cg;
        endgroup:edge_cg

        covergroup past_cg ();
            Past_cg: coverpoint sub_item.Addr
            {
                bins rom = {64'h0000_2000};
                bins finisher = {64'h0010_1000};
                bins clint = {64'h0201_0000};
                bins uart = {64'h1000_0100};
                bins dram = {64'h8400_0000};
            }
        endgroup:past_cg

        covergroup irq_cg ();
            Cause_cg: coverpoint sub_item.Cause { bins cause[] = {1, 3, 5, 7, 9, 11}; }
            Mode_cg: coverpoint sub_item.Priv { bins mode[] = {MachineMode, SupervisorMode, UserMode}; }
            ToS_cg: coverpoint sub_item.ToS { bins to_m = {0}; bins to_s = {1}; }
            CauseModeToS_cg: cross Cause_cg, Mode_cg, ToS_cg
            {
                ignore_bins machine_line = binsof(Cause_cg) intersect {3, 7, 11} && binsof(ToS_cg.to_s);
                ignore_bins to_lower = binsof(Mode_cg) intersect {MachineMode} && binsof(ToS_cg.to_s);
            }
        endgroup:irq_cg

        covergroup trap_cg ();
            Cause_cg: coverpoint sub_item.Cause { bins cause[] = {1, 2, 5, 7, 8, 9, 11, 12, 13, 15}; }
            ToS_cg: coverpoint sub_item.ToS { bins to_m = {0}; bins to_s = {1}; }
            CauseToS_cg: cross Cause_cg, ToS_cg { ignore_bins ecall_m = binsof(Cause_cg) intersect {11} && binsof(ToS_cg.to_s); }
        endgroup:trap_cg

        covergroup status_cg ();
            Mode_cg: coverpoint sub_item.Priv { bins mode[] = {MachineMode, SupervisorMode, UserMode}; }
            Sum_cg: coverpoint sub_item.Sum;
            Mxr_cg: coverpoint sub_item.Mxr;
            Mprv_cg: coverpoint sub_item.Mprv;
            Tvm_cg: coverpoint sub_item.Tvm;
            Tsr_cg: coverpoint sub_item.Tsr;
            Tw_cg: coverpoint sub_item.Tw;
            SumMode_cg: cross Sum_cg, Mode_cg;
            MxrMode_cg: cross Mxr_cg, Mode_cg;
            TvmMode_cg: cross Tvm_cg, Mode_cg { ignore_bins user = binsof(Mode_cg) intersect {UserMode}; }
            TsrMode_cg: cross Tsr_cg, Mode_cg { ignore_bins user = binsof(Mode_cg) intersect {UserMode}; }
        endgroup:status_cg

        covergroup finish_cg ();
            Value_cg: coverpoint sub_item.Value[15:0] iff (sub_item.Event == EV_COMMIT) { bins pass = {16'h5555}; bins fail = {16'h3333}; bins reset = {16'h7777}; bins ignored = default; }
            Result_cg: coverpoint sub_item.Value[0] iff (sub_item.Event == EV_FINISH) { bins fail = {0}; bins pass = {1}; }
            Divider_cg: coverpoint pclk_div iff (sub_item.Event == EV_FINISH) { bins div[] = {1, 2, 7}; }
        endgroup:finish_cg

        covergroup line_cg ();
            Line_cg: coverpoint sub_item.Event { bins line[] = {EV_SOFT, EV_TIMER, EV_MEXT, EV_SEXT, EV_UART}; }
            Level_cg: coverpoint sub_item.Value[0];
            LineLevel_cg: cross Line_cg, Level_cg;
        endgroup:line_cg

        covergroup reset_cg ();
            Reset_cg: coverpoint sub_item.Event { bins again = (EV_RESET => EV_RESET); }
            Divider_cg: coverpoint pclk_div { bins div[] = {1, 2, 7}; }
        endgroup:reset_cg

        // Constructs the subscriber and its covergroups.
        function new (string name = "soc_subscriber", uvm_component parent = null);
            super.new(name, parent);
            fetch_cg = new();
            data_cg = new();
            edge_cg = new();
            past_cg = new();
            irq_cg = new();
            trap_cg = new();
            status_cg = new();
            finish_cg = new();
            line_cg = new();
            reset_cg = new();
        endfunction:new

        // Samples the groups of one commit: its fetch, its trap or interrupt and its data access.
        function void sample_commit ();
            bit fetch_trap = sub_item.Trap && !sub_item.Interrupt && (sub_item.Cause inside {1, 12});
            status_cg.sample();
            if(sub_item.Trap && sub_item.Interrupt)
            begin
                irq_cg.sample();
                return;
            end
            if(sub_item.Trap)
                trap_cg.sample();
            page_fault = sub_item.Trap && (sub_item.Cause inside {12, 13, 15});
            access_fault = sub_item.Trap && (sub_item.Cause inside {1, 5, 7});
            fetch_region = soc_item::region(sub_item.Pc);
            if(!page_fault && (fetch_trap || !sub_item.Trap))
                fetch_cg.sample();
            if(sub_item.Access == A_NONE || page_fault || fetch_trap || (sub_item.Trap && !access_fault))
                return;
            data_region = soc_item::region(sub_item.Addr);
            data_cg.sample();
            past_cg.sample();
            if(data_region <= R_DRAM)
            begin
                offset = sub_item.Addr - REGION_BASE[data_region];
                last_offset = (64'd1 << REGION_LOG2[data_region]) - 1;
                edge_cg.sample();
            end
            if(data_region == R_FINISHER && sub_item.Access == A_STORE)
                finish_cg.sample();
        endfunction:sample_commit

        // Samples the groups that belong to the kind of the event.
        virtual function void write (soc_item t);
            sub_item = t;
            // Selects the groups by the kind of the event.
            case (t.Event)
                EV_COMMIT: sample_commit();
                EV_FINISH: finish_cg.sample();
                EV_RESET:  reset_cg.sample();
                EV_TX:     ;
                default:   line_cg.sample();
            endcase
        endfunction:write

    endclass:soc_subscriber

endpackage:soc_subscriber_pkg
