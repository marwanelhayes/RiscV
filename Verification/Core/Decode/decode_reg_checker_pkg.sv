// Used by decode_env_pkg.
package decode_reg_checker_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import decode_reg_block_pkg::*;

    // Used by decode_env_pkg.
    class decode_reg_checker extends uvm_component;
        `uvm_component_utils(decode_reg_checker)

        decode_reg_block          decode_regs;
        virtual decode_interface  vif;

        int cont_success, cont_fail;

        // Constructs the decode_reg_checker component with its name and parent.
        function new(string name = "decode_reg_checker", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        // Fetches the register block and the interface from the config database.
        virtual function void build_phase(uvm_phase phase);
            super.build_phase(phase);
            if(!uvm_config_db #(decode_reg_block)::get(this,"","REG_BLOCK",decode_regs))
                `uvm_fatal(get_type_name(), "reg_checker couldn't receive decode_regs")
            if(!uvm_config_db #(virtual decode_interface)::get(this,"","INTF",vif))
                `uvm_fatal(get_type_name(), "reg_checker couldn't receive interface")
        endfunction

        // Backdoor-compare one register to its mirror. peek() is blocking -> task.
        task compare_reg(uvm_reg r, string kind, output bit ok);
            uvm_reg_data_t hw, mir;
            uvm_status_e   status;
            mir = r.get_mirrored_value();
            r.peek(status, hw);
            void'(r.predict(mir, .kind(UVM_PREDICT_DIRECT)));
            ok = 1'b0;
            if(status != UVM_IS_OK)
                `uvm_error(get_type_name(), $sformatf("%s %s backdoor peek failed", kind, r.get_name()))
            else if(hw !== mir)
                `uvm_error(get_type_name(), $sformatf("%s %s mismatch: DUT=0x%0h mirror=0x%0h",
                    kind, r.get_name(), hw, mir))
            else
                ok = 1'b1;
        endtask

        // Starts the continuous register backdoor check in the run phase.
        virtual task run_phase(uvm_phase phase);
            fork
                continuous_watch();
            join_none
        endtask

        // Compares each register written in WB against the register backdoor on every negedge clock while out of reset.
        task continuous_watch();
            bit ok;
            forever begin
                @(negedge vif.clk);
                if(vif.rst) begin
                    if(vif.RegWriteW) begin
                        compare_reg(decode_regs.gpr_rf.regs[int'(vif.RdW)], "GPR", ok);
                        if(ok)
                            cont_success++;
                        else
                            cont_fail++;
                    end
                    if(vif.FPURegWriteW) begin
                        compare_reg(decode_regs.fpr_rf.regs[int'(vif.RdFW)], "FPR", ok);
                        if(ok)
                            cont_success++;
                        else
                            cont_fail++;
                    end
                end
            end
        endtask

        // Public: called by the test after the stimulus objection body.
        task do_final_sweep();
            bit ok;
            int fin_fail = 0;
            repeat(3) @(posedge vif.clk);
            foreach(decode_regs.gpr_rf.regs[i]) begin
                compare_reg(decode_regs.gpr_rf.regs[i], "GPR", ok);
                if(!ok)
                    fin_fail++;
            end
            foreach(decode_regs.fpr_rf.regs[i]) begin
                compare_reg(decode_regs.fpr_rf.regs[i], "FPR", ok);
                if(!ok)
                    fin_fail++;
            end
            if(fin_fail != 0)
                `uvm_error(get_type_name(), $sformatf("Final backdoor sweep: %0d register(s) mismatched", fin_fail))
            else
                `uvm_info(get_type_name(), "Final backdoor sweep: all 64 registers match mirror",UVM_LOW)
        endtask

        // Reports the continuous backdoor check success and failure counts.
        virtual function void report_phase(uvm_phase phase);
            super.report_phase(phase);
            `uvm_info(get_type_name(), $sformatf("Continuous backdoor: success=%0d fail=%0d",
                cont_success, cont_fail),UVM_LOW)
        endfunction

    endclass:decode_reg_checker

endpackage:decode_reg_checker_pkg
