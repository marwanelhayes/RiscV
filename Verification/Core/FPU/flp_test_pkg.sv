// Used by flp_top.
package flp_test_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import tb_base_pkg::*;
    import shared_pkg::*;
    import flp_item_pkg::*;
    import flp_env_pkg::*;
    import flp_seq_pkg::*;
    import flp_config_pkg::*;

    // Used by flp_top.
    class flp_test extends block_test #(flp_config, flp_env, flp_seq, virtual flp_interface);

        `uvm_component_utils(flp_test)

        // Constructs the flp_test component with its name and parent.
        function new (string name = "flp_test", uvm_component parent = null);
            super.new(name,parent);
        endfunction:new

        // Check the response bits and flags independently of the arithmetic predictor.
        task check_result(flp_item op, logic [63:0] bits, logic [4:0] flags);
            virtual flp_interface vif = configuration.vif;
            op.valid = 1;
            vif.drv2intf(op);
            op.valid = 0;
            vif.drv2intf(op);
            repeat (100)
            begin
                @(vif.pck);
                if (vif.pck.done)
                begin
                    if ({vif.pck.Result, vif.pck.Fflags} !== {bits, flags})
                        `uvm_error(get_type_name(), $sformatf("%s expected %h flags %h got %h flags %h",
                            op.convert2str(), bits, flags, vif.pck.Result, vif.pck.Fflags))
                    return;
                end
            end
            `uvm_fatal(get_type_name(), "No response to a directed floating-point operation")
        endtask:check_result

        // Exercise single rounding below a midpoint and exact cancellation before random traffic.
        virtual task pre_main();
            flp_item op = flp_item::type_id::create("op");
            wait (configuration.vif.rst === 1'b1);
            op.rst = 1;
            op.hold = 0;
            op.IntA = '0;
            op.Fmt = SINGLE;
            op.operation = FMADD_S;
            op.InA = 64'hFFFFFFFF3F800001;
            op.InB = 64'hFFFFFFFF3FC00000;
            op.InC = 64'hFFFFFFFFA1800000;
            for (int i = 0; i <= 4; i++)
            begin
                op.round_mode = round_mode_t'(i);
                if (op.round_mode == RUP)
                    check_result(op, 64'hFFFFFFFF3FC00002, 5'h01);
                else
                    check_result(op, 64'hFFFFFFFF3FC00001, 5'h01);
            end
            op.round_mode = RDN;
            op.InA = 64'hFFFFFFFF3F800000;
            op.InB = op.InA;
            op.InC = 64'hFFFFFFFFBF800000;
            check_result(op, 64'hFFFFFFFF80000000, 5'h00);
            op.Fmt = DOUBLE;
            op.round_mode = RNE;
            op.operation = FDIV_S;
            op.InA = 64'h001FFFFFFFFFFFFF;
            op.InB = 64'h4000000000000000;
            check_result(op, 64'h0010000000000000, 5'h03);
            op.operation = FSQRT_S;
            op.InA = 64'h0000000000000001;
            check_result(op, 64'h1E60000000000000, 5'h00);
            `uvm_info("DIRECTED", "DIRECTED flp_golden_vectors", UVM_LOW)
        endtask:pre_main

        // Runs the reset and held-request scenarios after the main sequence.
        virtual task post_main ();
            flp_directed_seq directed;
            flp_value_seq    values;
            directed = flp_directed_seq::type_id::create("directed");
            directed.vif = configuration.vif;
            directed.start(env.agent.seq);
            values = flp_value_seq::type_id::create("values");
            values.vif = configuration.vif;
            values.start(env.agent.seq);
        endtask:post_main

    endclass:flp_test

endpackage:flp_test_pkg
