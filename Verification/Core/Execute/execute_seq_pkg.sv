// Used by execute_test_pkg.
package execute_seq_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import tb_base_pkg::*;
    import execute_item_pkg::*;

    // Used by execute_test_pkg.
    class execute_seq extends base_seq #(execute_item);

        `uvm_object_utils(execute_seq)

        // Constructs the execute_seq object with its name.
        function new (string name = "execute_seq");
            super.new(name);
            num_items = 10000;
        endfunction:new

    endclass:execute_seq

    // Used by execute_test_pkg.
    class execute_directed_seq extends base_seq #(execute_item);

        `uvm_object_utils(execute_directed_seq)

        localparam int XL = FINAL_DATA_WIDTH;

        virtual execute_interface vif;

        // Constructs the execute_directed_seq object with its name.
        function new (string name = "execute_directed_seq");
            super.new(name);
        endfunction:new

        // Randomizes the item as a live, unforwarded, undisturbed instruction of one kind and operation.
        function void make (ex_kind_t k, alu_operation_t op = ADD, logic [2:0] f3 = 3'b000,
                            fpu_operation_t fop = NOOPERATION, flp_t fmt = SINGLE);
            if (!item.randomize() with {rst == 1; kind == k; raw_csr == 0; FetchExcE == 0; DataExcM == 0; MemStallBit == 0;
                                        TimerInterrupt == 0; ExternalInterrupt == 0; SoftwareInterrupt == 0; SExternalInterrupt == 0;
                                        ForwardAE == 0; ForwardBE == 0;
                                        ForwardFloatingAE == 0; ForwardFloatingBE == 0; ForwardFloatingCE == 0;
                                        (k inside {K_ALU, K_W}) -> ALUControlE == op;
                                        (k == K_BRANCH) -> funct3E == f3;
                                        (k == K_FP) -> ((FPUControlE == fop) && (FmtE == fmt) && (RoundModeE == RNE));})
                `uvm_fatal(get_type_name(), "Cannot randomize directed item")
        endfunction:make

        // Sends the prepared item to the driver.
        task send ();
            start_item(item);
            finish_item(item);
        endtask:send

        // Sends a number of bubbles.
        task bubbles (int n);
            repeat (n)
            begin
                make(K_BUBBLE);
                send();
            end
        endtask:bubbles

        // Sends the prepared item, then bubbles until EX no longer stalls and the following flush has passed.
        task issue ();
            int n;
            send();
            n = 0;
            do
            begin
                bubbles(1);
                n++;
            end
            while (vif.pck.StallE && (n < 600));
            if (vif.pck.StallE)
                `uvm_error(get_type_name(), "EX did not complete within 600 cycles")
            bubbles(2);
        endtask:issue

        // Holds reset and then lets the stage settle.
        task reset_stage ();
            make(K_BUBBLE);
            item.rst = 1'b0;
            send();
            send();
            bubbles(3);
        endtask:reset_stage

        // Returns corner value i (0, 1, -1, MIN, MAX, 0101.., 1010..) at XLEN, or in the low word under random upper bits.
        function logic [XL-1:0] corner (int i, bit word);
            logic [63:0] m, v;
            m = 64'hFFFF_FFFF_FFFF_FFFF >> (64 - (word ? 32 : XL));
            // Selects the pattern of the corner index.
            case (i)
                0: v = '0;
                1: v = 64'd1;
                2: v = m;
                3: v = (m >> 1) + 64'd1;
                4: v = m >> 1;
                5: v = m & 64'h5555_5555_5555_5555;
                default: v = m & 64'hAAAA_AAAA_AAAA_AAAA;
            endcase
            if (word)
                v[63:32] = $urandom;
            return XL'(v);
        endfunction:corner

        // Issues one register-register ALU, multiply or divide instruction with the given operands.
        task alu_op (alu_operation_t op, bit word, logic [XL-1:0] a, logic [XL-1:0] b);
            make(word ? K_W : K_ALU, op);
            item.RD1E = a;
            item.RD2E = b;
            if (op inside {DIV, DIVU, REM, REMU})
                issue();
            else
                send();
        endtask:alu_op

        // Divides by zero and overflows with every divide and remainder operation.
        task div_corners ();
            alu_operation_t ops [4] = '{DIV, DIVU, REM, REMU};
            for (int w = 0; w <= ((XL == 64) ? 1 : 0); w++)
                foreach (ops[k])
                begin
                    for (int i = 0; i < 5; i++)
                        alu_op(ops[k], w[0], corner(i, w[0]), corner(0, w[0]));
                    alu_op(ops[k], w[0], corner(3, w[0]), corner(2, w[0]));
                end
            `uvm_info("DIRECTED", "DIRECTED execute_div_corners", UVM_LOW)
        endtask:div_corners

        // Applies the corner operands to every ALU, multiply, divide and branch operation.
        task operand_corners ();
            alu_operation_t ops [14] = '{ADD, SUB, AND, OR, XOR, SLT, SLTU, SLL, SRL, SRA, MUL, MULH, MULHSU, MULHU};
            alu_operation_t word_ops [6] = '{ADD, SUB, SLL, SRL, SRA, MUL};
            alu_operation_t div_ops [4] = '{DIV, DIVU, REM, REMU};
            logic [2:0] branches [6] = '{3'b000, 3'b001, 3'b100, 3'b101, 3'b110, 3'b111};
            for (int i = 0; i < 7; i++)
                for (int j = 0; j < 7; j++)
                begin
                    foreach (ops[k])
                        alu_op(ops[k], 1'b0, corner(i, 1'b0), corner(j, 1'b0));
                    foreach (branches[k])
                    begin
                        make(K_BRANCH, ADD, branches[k]);
                        item.RD1E = corner(i, 1'b0);
                        item.RD2E = corner(j, 1'b0);
                        send();
                    end
                    if (XL == 64)
                        foreach (word_ops[k])
                            alu_op(word_ops[k], 1'b1, corner(i, 1'b1), corner(j, 1'b1));
                end
            for (int w = 0; w <= ((XL == 64) ? 1 : 0); w++)
                foreach (div_ops[k])
                    for (int i = 0; i < 7; i++)
                        alu_op(div_ops[k], w[0], corner(i, w[0]), corner((i + k + 1) % 7, w[0]));
            `uvm_info("DIRECTED", "DIRECTED execute_operand_corners", UVM_LOW)
        endtask:operand_corners

        // Writes a CSR from rs1.
        task csr_put (csr_index_t index, logic [XL-1:0] value);
            make(K_CSR);
            item.CsrIndexE = index;
            item.CsrOperationE = csrrw;
            item.Rs1E = ra;
            item.RD1E = value;
            issue();
        endtask:csr_put

        // Reads a CSR without writing it.
        task csr_get (csr_index_t index);
            make(K_CSR);
            item.CsrIndexE = index;
            item.CsrOperationE = csrrs;
            item.Rs1E = zero;
            issue();
        endtask:csr_get

        // Issues each FP operation once in each of its formats, one at a time with finite operands.
        task fp_bounded ();
            fpu_operation_t ops [$] = '{FADD_S, FSUB_S, FMUL_S, FDIV_S, FSQRT_S, FSGNJ_S, FSGNJN_S, FSGNJX_S, FMIN_S, FMAX_S,
                                        FCVT_W_S, FCVT_WU_S, FMV_X_S, FEQ_S, FLT_S, FLE_S, FCLASS_S, FCVT_S_W, FCVT_S_WU,
                                        FMV_S_X, FMADD_S, FMSUB_S, FNMSUB_S, FNMADD_S, FCVT_S_D, FCVT_D_S};
            flp_t fmts [2] = '{SINGLE, DOUBLE};
            if (XL == 64)
                ops = {ops, FCVT_L_S, FCVT_LU_S, FCVT_S_L, FCVT_S_LU};
            csr_put(mstatus, XL'('h6000));
            foreach (ops[i])
                foreach (fmts[f])
                begin
                    if ((ops[i] == FCVT_S_D && fmts[f] == DOUBLE) || (ops[i] == FCVT_D_S && fmts[f] == SINGLE) ||
                        (XL == 32 && fmts[f] == DOUBLE && (ops[i] inside {FMV_X_S, FMV_S_X})))
                        continue;
                    make(K_FP, ADD, 3'b000, ops[i], fmts[f]);
                    item.RD1E = XL'(7);
                    item.RD1FE = (ops[i] == FCVT_D_S || (fmts[f] == SINGLE && ops[i] != FCVT_S_D)) ?
                                 64'hFFFF_FFFF_4040_0000 : 64'h4008_0000_0000_0000;
                    item.RD2FE = (fmts[f] == SINGLE) ? 64'hFFFF_FFFF_40E0_0000 : 64'h401C_0000_0000_0000;
                    item.RD3FE = item.RD1FE;
                    issue();
                end
            `uvm_info("DIRECTED", "DIRECTED execute_fp_bounded", UVM_LOW)
        endtask:fp_bounded

        // Reads mtval and stval after an illegal instruction and illegal CSR accesses, each preloaded with ones.
        task illegal_tval ();
            reset_stage();
            csr_put(mtval, '1);
            make(K_ILLEGAL);
            issue();
            csr_get(mtval);
            csr_put(mtval, '1);
            csr_put(mhartid, '1);
            csr_get(mtval);
            csr_put(mtval, '1);
            csr_get(csr_index_t'(12'h7C0));
            csr_get(mtval);
            csr_put(medeleg, XL'('h4));
            csr_put(mstatus, XL'('h800));
            make(K_MRET);
            issue();
            csr_put(csr_index_t'(12'h143), '1);
            make(K_ILLEGAL);
            issue();
            csr_get(csr_index_t'(12'h143));
            csr_put(csr_index_t'(12'h143), '1);
            csr_get(mstatus);
            csr_get(csr_index_t'(12'h143));
            `uvm_info("DIRECTED", "DIRECTED execute_illegal_tval", UVM_LOW)
        endtask:illegal_tval

        // Issues FENCE.I alone, under a memory stall and directly behind a trapping and a serializing instruction.
        task fence_i ();
            ex_kind_t ahead [3] = '{K_NOP, K_ECALL, K_CSR};
            reset_stage();
            foreach (ahead[i])
            begin
                make(ahead[i]);
                if (ahead[i] == K_CSR)
                begin
                    item.CsrIndexE = mscratch;
                    item.CsrOperationE = csrrw;
                    item.Rs1E = ra;
                end
                send();
                make(K_NOP);
                item.FenceIE = 1'b1;
                send();
                item.FenceIE = 1'b0;
                bubbles(3);
            end
            make(K_NOP);
            item.FenceIE = 1'b1;
            send();
            item.FenceIE = 1'b0;
            make(K_BUBBLE);
            item.MemStallBit = 1'b1;
            send();
            drain();
            `uvm_info("DIRECTED", "DIRECTED execute_fence_i", UVM_LOW)
        endtask:fence_i

        // Sends bubbles until EX no longer stalls and the following flush has passed.
        task drain ();
            do
                bubbles(1);
            while (vif.pck.StallE);
            bubbles(2);
        endtask:drain

        // Sends FP operations and FP stores back to back with random forwarding and NaN boxing, under every rounding mode.
        task fp_forward ();
            csr_put(mstatus, XL'('h6000));
            for (int r = 0; r <= 4; r++)
            begin
                csr_put(frm, XL'(r));
                repeat (1500)
                begin
                    if (!item.randomize() with {rst == 1; kind inside {K_FP, K_FSW, K_FSD}; raw_csr == 0; FetchExcE == 0;
                                                DataExcM == 0; MemStallBit == 0; TimerInterrupt == 0; ExternalInterrupt == 0;
                                                SoftwareInterrupt == 0; SExternalInterrupt == 0;})
                        `uvm_fatal(get_type_name(), "Cannot randomize FP stream item")
                    send();
                end
                drain();
            end
            `uvm_info("DIRECTED", "DIRECTED execute_fp_forward", UVM_LOW)
        endtask:fp_forward

        // Raises each FP exception flag and reads the FP CSRs, one of them directly ahead of an FP operation.
        task fp_flags ();
            fpu_operation_t ops [4] = '{FDIV_S, FSQRT_S, FMUL_S, FMUL_S};
            logic [31:0] a [4] = '{32'h3F80_0000, 32'hBF80_0000, 32'h7F7F_FFFF, 32'h0080_0000};
            logic [31:0] b [4] = '{32'h0000_0000, 32'h3F80_0000, 32'h7F7F_FFFF, 32'h0080_0000};
            csr_index_t csrs [3] = '{fflags, frm, fcsr};
            csr_put(mstatus, XL'('h6000));
            csr_put(frm, '0);
            foreach (ops[i])
            begin
                make(K_FP, ADD, 3'b000, ops[i], SINGLE);
                item.RD1FE = {32'hFFFF_FFFF, a[i]};
                item.RD2FE = {32'hFFFF_FFFF, b[i]};
                issue();
            end
            foreach (csrs[i])
            begin
                csr_get(csrs[i]);
                make(K_CSR);
                item.CsrIndexE = csrs[i];
                item.CsrOperationE = csrrs;
                item.Rs1E = zero;
                send();
                make(K_FP, ADD, 3'b000, FADD_S, SINGLE);
                send();
                drain();
            end
            `uvm_info("DIRECTED", "DIRECTED execute_fp_flags", UVM_LOW)
        endtask:fp_flags

        // Issues FLD and FSD to an aligned address, a word address and an unaligned address.
        task fp_double_address ();
            ex_kind_t kinds [2] = '{K_FLD, K_FSD};
            int offsets [3] = '{0, 4, 1};
            csr_put(mstatus, XL'('h6000));
            foreach (kinds[k])
                foreach (offsets[o])
                begin
                    make(kinds[k]);
                    item.RD1E = XL'('h1000);
                    item.SignImmE = XL'(offsets[o]);
                    issue();
                end
            `uvm_info("DIRECTED", "DIRECTED execute_fp_double_address", UVM_LOW)
        endtask:fp_double_address

        // Writes all-ones ASID in each satp mode, sets SUM and MXR, calls from U and S and sends the SYSTEM operation code.
        task privileged ();
            priv_mode_t modes [2] = '{UserMode, SupervisorMode};
            reset_stage();
            if (XL == 64)
                for (int m = 8; m <= 10; m++)
                    csr_put(satp, XL'({4'(m), 16'hFFFF, 44'h0}));
            else
                csr_put(satp, XL'({1'b1, 9'h1FF, 22'h0}));
            csr_put(satp, '0);
            csr_put(mstatus, XL'('hC0000));
            csr_get(mstatus);
            foreach (modes[i])
            begin
                reset_stage();
                csr_put(mstatus, XL'(modes[i]) << 11);
                make(K_MRET);
                issue();
                make(K_ECALL);
                issue();
            end
            make(K_NOP);
            item.CsrOperationE = system;
            issue();
            `uvm_info("DIRECTED", "DIRECTED execute_privileged", UVM_LOW)
        endtask:privileged

        // Runs every directed group from a freshly reset stage.
        virtual task body ();
            if (!uvm_config_db #(virtual execute_interface)::get(null, "", "INTF", vif))
                `uvm_fatal(get_type_name(), "Couldn't receive interface")
            item = execute_item::type_id::create("item");
            reset_stage();
            div_corners();
            operand_corners();
            fp_bounded();
            illegal_tval();
            reset_stage();
            fp_flags();
            fp_double_address();
            fp_forward();
            privileged();
            fence_i();
        endtask:body

    endclass:execute_directed_seq

endpackage:execute_seq_pkg
