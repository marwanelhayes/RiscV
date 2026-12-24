// Used by decode_test_pkg.
package decode_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import decode_item_pkg::*;

    // Used by decode_test_pkg.
    class decode_seq extends base_seq #(decode_item);

        `uvm_object_utils(decode_seq)

        // Constructs the decode_seq object with its name.
        function new (string name = "decode_seq");
            super.new(name);
            num_items = 100000;
        endfunction:new

    endclass:decode_seq

    // Used by decode_test_pkg.
    class decode_directed_seq extends base_seq #(decode_item);

        `uvm_object_utils(decode_directed_seq)

        // Constructs the decode_directed_seq object with its name.
        function new (string name = "decode_directed_seq");
            super.new(name);
        endfunction:new

        // Sends one valid instruction word with the given FS state and integer write-back.
        task send (logic [INSTR_WIDTH-1:0] word, bit fs_off, bit write, gpr_t rd, logic [FINAL_DATA_WIDTH-1:0] value);
            start_item(item);
            if (!item.randomize() with {rst == 1; ValidD == 1; FetchExcD == 0; StallE == 0; FlushE == 0; legalish == 0;
                                        InstructionD == word; FsOff == fs_off; RegWriteW == write; RdW == rd; ResultW == value;})
                `uvm_fatal(get_type_name(), "Cannot randomize directed decode item")
            finish_item(item);
        endtask:send

        // Sends every FP operation, format and conversion selector, and the four fused multiply-add opcodes, with FS on.
        task fp_words ();
            logic [4:0] funct5 [] = '{5'h00, 5'h01, 5'h02, 5'h03, 5'h04, 5'h05, 5'h08, 5'h0B, 5'h14, 5'h18, 5'h1A, 5'h1C, 5'h1E};
            foreach (funct5[i])
                for (int k = 0; k < 24; k++)
                    send({funct5[i], 1'b0, k[0], 3'b000, k[2:1], 5'd1, 3'(k / 8), 5'd3, 7'h53}, 0, 0, ra, '0);
            for (int k = 0; k < 8; k++)
                send({5'd4, 1'b0, k[0], 5'd2, 5'd1, 3'b000, 5'd3, 3'b100, k[2:1], 2'b11}, 0, 0, ra, '0);
            `uvm_info("DIRECTED", "DIRECTED decode_fp_words", UVM_LOW)
        endtask:fp_words

        // Sends the reserved illegal words, then writes x0 and reads it back through both source ports.
        virtual task body ();
            logic [INSTR_WIDTH-1:0] illegal_words [] = '{32'h0000_0000, 32'hFFFF_FFFF, 32'h0000_007F, 32'h0000_000B,
                                                         32'h0000_002B, 32'h0000_005B, 32'h0000_007B, 32'hFE00_0033};
            logic [FINAL_DATA_WIDTH-1:0] values [] = '{'1, FINAL_DATA_WIDTH'(1), FINAL_DATA_WIDTH'(64'hA5A5_5A5A_A5A5_5A5A)};
            item = decode_item::type_id::create("item");
            foreach (illegal_words[i])
                for (int fs = 0; fs < 2; fs++)
                    send(illegal_words[i], fs, 0, ra, '0);
            `uvm_info("DIRECTED", "DIRECTED decode_illegal_words", UVM_LOW)
            foreach (values[i])
            begin
                send(32'h0000_0033, 0, 1, zero, values[i]);
                send(32'h0000_0033, 0, 0, ra, '0);
            end
            `uvm_info("DIRECTED", "DIRECTED decode_x0_write", UVM_LOW)
            fp_words();
        endtask:body

    endclass:decode_directed_seq

endpackage:decode_seq_pkg
