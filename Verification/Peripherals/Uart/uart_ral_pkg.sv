// Used by uart_env_pkg.
package uart_ral_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import uart_predictor_pkg::*;

    // Used by uart_reg_block in this package and uart_env_pkg as the byte register type.
    class uart_byte_reg extends uvm_reg;

        `uvm_object_utils(uart_byte_reg)

        uvm_reg_field val;
        uvm_reg       lcr;
        uvm_reg_map   lcr_map;
        int           dlab_req = -1;
        uart_predictor pred;
        virtual uart_interface vif;

        // Creates the byte register with its name.
        function new (string name = "uart_byte_reg");
            super.new(name, 8, UVM_NO_COVERAGE);
        endfunction:new

        // Creates and configures the field in the low bits of the register.
        function void build_field (int unsigned bits, string access, bit volatile, uvm_reg_data_t reset);
            val = uvm_reg_field::type_id::create("val");
            val.configure(this, bits, 0, access, volatile, reset, 1, 0, 1);
        endfunction:build_field

        // Writes the DLAB bit of the LCR when the access needs it.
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

        // Waits for the falling clock edge so that a backdoor access lands between clock edges.
        virtual task pre_write (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                @(negedge vif.clk);
            set_dlab(rw);
        endtask:pre_write

        // Sets the DLAB state before a read of a DLAB-sensitive register.
        virtual task pre_read (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                @(negedge vif.clk);
            set_dlab(rw);
        endtask:pre_read

        // Mirrors a backdoor deposit into the predictor, which models APB accesses only.
        virtual task post_write (uvm_reg_item rw);
            if(rw.path == UVM_BACKDOOR)
                pred.poke(get_name(), 8'(rw.value[0]));
        endtask:post_write

    endclass:uart_byte_reg

    // Used by uart_env_pkg as the register model.
    class uart_reg_block extends uvm_reg_block;

        `uvm_object_utils(uart_reg_block)

        uart_byte_reg thr, rbr, ier, fcr, iir, lcr, mcr, lsr, msr, scr, dll, dlm;
        uvm_reg_map   dlab_map;

        // Creates the register block with its name and no coverage.
        function new (string name = "uart_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction:new

        // Creates and configures a byte register from its name, width, access, volatility, reset value and DLAB need.
        function uart_byte_reg make (string name, int unsigned bits, string access, bit volatile,
                                     uvm_reg_data_t reset, string hdl, int dlab);
            uart_byte_reg r;
            r = uart_byte_reg::type_id::create(name);
            r.configure(this, null, "");
            r.build_field(bits, access, volatile, reset);
            if(hdl != "")
                r.add_hdl_path_slice(hdl, 0, bits);
            r.lcr = lcr;
            r.lcr_map = default_map;
            r.dlab_req = dlab;
            return r;
        endfunction:make

        // Builds the default and DLAB maps with the UART registers.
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
            mcr = make("MCR", 6, "RW", 0, 6'h00, "Mcr", -1);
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
