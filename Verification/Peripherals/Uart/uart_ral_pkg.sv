// =============================================================================
// uart_ral_pkg.sv
// -----------------------------------------------------------------------------
// Register model of the UART (frontdoor through apb_reg_adapter, backdoor into
// the DUT registers by hierarchical path).
//
// Byte registers, one byte of the bus each: the map has a 1-byte bus and byte
// addressing, the driver steers the byte into lane PAddr%4 (uart_interface).
//   default_map (DLAB = 0): 0 THR (WO) / RBR (RO), 1 IER, 2 FCR (WO) / IIR (RO),
//                           3 LCR, 4 MCR, 5 LSR (RO), 6 MSR (RO), 7 SCR
//   dlab_map    (DLAB = 1): 0 DLL, 1 DLM
// DLAB banking: a register that needs a DLAB state sets it first with a frontdoor
// LCR write (pre_write / pre_read of uart_byte_reg), from the LCR mirror. This
// is also what Linux does around a divisor access.
//
// Volatile registers and the built-in sequences. The card (B7, W3 "Unit envs")
// excludes the registers that are volatile by spec from bit-bash and from the
// reset compare: UART RBR (a read pops the FIFO), IIR, LSR, MSR (they follow the
// FIFO / interrupt state). uart_env sets NO_REG_BIT_BASH_TEST and
// NO_REG_HW_RESET_TEST on exactly these four; every other register runs all
// three built-in sequences. THR has no state, so its backdoor is TxByte (the last
// byte written); its byte stream is checked by the scoreboard.
// =============================================================================
package uart_ral_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uart_predictor_pkg::*;

    // =========================================================================
    // uart_byte_reg: one byte register with an optional DLAB requirement
    // =========================================================================
    class uart_byte_reg extends uvm_reg;

        `uvm_object_utils(uart_byte_reg)

        uvm_reg_field val;
        uvm_reg       lcr;              // LCR model: DLAB is its bit 7
        uvm_reg_map   lcr_map;
        int           dlab_req = -1;    // DLAB the register needs (0, 1), -1 = none
        uart_predictor pred;            // told about every backdoor write

        function new (string name = "uart_byte_reg", int unsigned n_bits = 8);
            super.new(name, n_bits, UVM_NO_COVERAGE);
        endfunction:new

        function void build_field (string access, bit volatile, uvm_reg_data_t reset);
            val = uvm_reg_field::type_id::create("val");
            val.configure(this, get_n_bits(), 0, access, volatile, reset, 1, 0, 1);
        endfunction:build_field

        task set_dlab (uvm_reg_item rw);
            uvm_status_e status;
            uvm_reg_data_t v;
            if(dlab_req < 0 || rw.path == UVM_BACKDOOR)
                return;
            v = lcr.get_mirrored_value();
            if(v[7] != dlab_req[0])
            begin
                v[7] = dlab_req[0];
                lcr.write(status, v, UVM_FRONTDOOR, lcr_map, rw.parent);
            end
        endtask:set_dlab

        // A backdoor access lands between clock edges (#1), never in the edge's
        // race with the DUT flops and the predictor's update of that edge
        virtual task pre_write (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                #1;
            set_dlab(rw);
        endtask:pre_write

        virtual task pre_read (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                #1;
            set_dlab(rw);
        endtask:pre_read

        // The predictor models APB accesses only: a deposit has to be mirrored into it
        virtual task post_write (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                pred.poke(get_name(), 8'(rw.value[0]));
        endtask:post_write

    endclass:uart_byte_reg

    // =========================================================================
    // uart_reg_block: the UART registers and their two maps
    // =========================================================================
    class uart_reg_block extends uvm_reg_block;

        `uvm_object_utils(uart_reg_block)

        uart_byte_reg thr, rbr, ier, fcr, iir, lcr, mcr, lsr, msr, scr, dll, dlm;
        uvm_reg_map   dlab_map;

        function new (string name = "uart_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction:new

        // name, width, access, volatile, reset value, DUT register (backdoor), DLAB needed
        function uart_byte_reg make (string name, int unsigned bits, string access, bit volatile,
                                     uvm_reg_data_t reset, string hdl, int dlab);
            uart_byte_reg r;
            r = new(name, bits);
            r.configure(this, null, "");
            r.build_field(access, volatile, reset);
            if(hdl != "")
                r.add_hdl_path_slice(hdl, 0, bits);
            r.lcr = lcr;
            r.lcr_map = default_map;
            r.dlab_req = dlab;
            return r;
        endfunction:make

        virtual function void build ();
            default_map = create_map("default_map", 'h0, 1, UVM_LITTLE_ENDIAN, 1);
            dlab_map = create_map("dlab_map", 'h0, 1, UVM_LITTLE_ENDIAN, 1);
            add_hdl_path("uart_top.DUT");

            lcr = make("LCR", 8, "RW", 0, 8'h00, "Lcr", -1);
            lcr.lcr = lcr;
            thr = make("THR", 8, "WO", 0, 8'h00, "TxByte", 0);
            rbr = make("RBR", 8, "RO", 1, 8'h00, "RbrData", 0);
            ier = make("IER", 4, "RW", 0, 4'h0, "Ier", 0);
            fcr = make("FCR", 8, "WO", 0, 8'h00, "", -1);
            iir = make("IIR", 8, "RO", 1, 8'h01, "Iir", -1);
            mcr = make("MCR", 8, "RW", 0, 8'h00, "Mcr", -1);
            lsr = make("LSR", 8, "RO", 1, 8'h60, "Lsr", -1);
            msr = make("MSR", 8, "RO", 1, 8'hB0, "Msr", -1);
            scr = make("SCR", 8, "RW", 0, 8'h00, "Scr", -1);
            dll = make("DLL", 8, "RW", 0, 8'h00, "Dll", 1);
            dlm = make("DLM", 8, "RW", 0, 8'h00, "Dlm", 1);

            default_map.add_reg(thr, 'h0, "WO");
            default_map.add_reg(rbr, 'h0, "RO");
            default_map.add_reg(ier, 'h1, "RW");
            default_map.add_reg(fcr, 'h2, "WO");
            default_map.add_reg(iir, 'h2, "RO");
            default_map.add_reg(lcr, 'h3, "RW");
            default_map.add_reg(mcr, 'h4, "RW");
            default_map.add_reg(lsr, 'h5, "RO");
            default_map.add_reg(msr, 'h6, "RO");
            default_map.add_reg(scr, 'h7, "RW");
            dlab_map.add_reg(dll, 'h0, "RW");
            dlab_map.add_reg(dlm, 'h1, "RW");
        endfunction:build

    endclass:uart_reg_block

endpackage:uart_ral_pkg
