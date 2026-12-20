// Used by csr_env_pkg, csr_predictor_pkg and csr_reg_checker_pkg.
package csr_reg_block_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    `include "csr_defs.sv"

    // Used by csr_reg_block as the register type.
    class csr_reg extends uvm_reg;
        `uvm_object_utils(csr_reg)

        // Constructs the CSR register with the given name.
        function new(string name = "csr_reg");
            super.new(name, FINAL_DATA_WIDTH, UVM_NO_COVERAGE);
        endfunction

        // Adds a stored field and its backdoor path to the register.
        function void add_stored_field(string fname, int lsb, int size, string hdl, uvm_reg_data_t reset_value = 0);
            uvm_reg_field f = uvm_reg_field::type_id::create(fname);
            f.configure(this, size, lsb, "RW", 1, reset_value, 1, 0, 1);
            add_hdl_path_slice(hdl, lsb, size);
        endfunction
    endclass

    // Instantiated in csr_env as reg_block.
    class csr_reg_block extends uvm_reg_block;
        `uvm_object_utils(csr_reg_block)

        csr_reg regs[csr_index_t];

        // Constructs the register block with the given name.
        function new(string name = "csr_reg_block");
            super.new(name, UVM_NO_COVERAGE);
        endfunction

        // Creates and configures the register at index, then returns it.
        function csr_reg add_csr(csr_index_t index, string name);
            regs[index] = csr_reg::type_id::create(name);
            regs[index].configure(this, null, "");
            return regs[index];
        endfunction

        // Adds the CSR fields, maps the registers into the default map, and sets the HDL root path.
        virtual function void build();
            csr_reg r;
            configure(null);
            default_map = create_map("default_map", 0, FINAL_DATA_WIDTH/8, UVM_LITTLE_ENDIAN, 0);
            r = add_csr(fflags,   "fflags");
            r.add_stored_field("value", 0, 5, "Fflags");
            r = add_csr(frm,      "frm");
            r.add_stored_field("value", 0, 3, "Frm");
            r = add_csr(mstatus,  "mstatus");
            r.add_stored_field("mie", `MIE, 1, "MStatusMIE");
                                               r.add_stored_field("mpie", `MPIE, 1, "MStatusMPIE");
                                               r.add_stored_field("mpp", `MPPS, 2, "MStatusMPP");
                                               r.add_stored_field("mprv", `MPRV, 1, "MStatusMPRV");
                                               r.add_stored_field("tw", `TW, 1, "MStatusTW");
                                               r.add_stored_field("fs", `FSS, 2, "MStatusFS");
                                               r.add_stored_field("sie", `SIE, 1, "MStatusSIE");
                                               r.add_stored_field("spie", `SPIE, 1, "MStatusSPIE");
                                               r.add_stored_field("spp", `SPP, 1, "MStatusSPP");
                                               r.add_stored_field("tsr", `TSR, 1, "MStatusTSR");
                                               r.add_stored_field("sum", `SUM, 1, "MStatusSUM");
                                               r.add_stored_field("mxr", `MXR, 1, "MStatusMXR");
                                               r.add_stored_field("tvm", `TVM, 1, "MStatusTVM");
            r = add_csr(sstatus,  "sstatus");
            r.add_stored_field("sie", `SIE, 1, "MStatusSIE");
                                               r.add_stored_field("spie", `SPIE, 1, "MStatusSPIE");
                                               r.add_stored_field("spp", `SPP, 1, "MStatusSPP");
                                               r.add_stored_field("fs", `FSS, 2, "MStatusFS");
                                               r.add_stored_field("sum", `SUM, 1, "MStatusSUM");
                                               r.add_stored_field("mxr", `MXR, 1, "MStatusMXR");
            r = add_csr(mie,      "mie");
            r.add_stored_field("msie", `MS_I, 1, "MieMSIE");
                                               r.add_stored_field("mtie", `MT_I, 1, "MieMTIE");
                                               r.add_stored_field("meie", `ME_I, 1, "MieMEIE");
                                               r.add_stored_field("ssie", `SS_I, 1, "MieSSIE");
                                               r.add_stored_field("stie", `ST_I, 1, "MieSTIE");
                                               r.add_stored_field("seie", `SE_I, 1, "MieSEIE");
            r = add_csr(mip,      "mip");
            r.add_stored_field("ssip", `SS_I, 1, "MipSsip");
                                               r.add_stored_field("stip", `ST_I, 1, "MipStip");
                                               r.add_stored_field("seip", `SE_I, 1, "MipSeipSw");
            r = add_csr(medeleg,  "medeleg");
            r.add_stored_field("value", 0, 20, "Medeleg");
            r = add_csr(mideleg,  "mideleg");
            r.add_stored_field("ssi", `SS_I, 1, "Mideleg[0]");
                                               r.add_stored_field("sti", `ST_I, 1, "Mideleg[1]");
                                               r.add_stored_field("sei", `SE_I, 1, "Mideleg[2]");
            r = add_csr(scounteren, "scounteren");
            r.add_stored_field("value", 0, 3, "Scounteren");
            r = add_csr(stvec,    "stvec");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Stvec");
            r = add_csr(sscratch, "sscratch");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Sscratch");
            r = add_csr(sepc,     "sepc");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Sepc");
            r = add_csr(scause,   "scause");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Scause");
            r = add_csr(stval,    "stval");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Stval");
            r = add_csr(satp,     "satp");
            if(FINAL_DATA_WIDTH == 64)
            begin
                r.add_stored_field("mode", 60, 4, "SatpMode");
                r.add_stored_field("asid", 44, MMU_ASID_W, "SatpAsid");
            end
            else
            begin
                r.add_stored_field("mode", 31, 1, "SatpMode");
                r.add_stored_field("asid", 22, MMU_ASID_W, "SatpAsid");
            end
            r.add_stored_field("ppn", 0, MMU_PPN_W, "SatpPpn");
            r = add_csr(menvcfg,  "menvcfg");
            r.add_stored_field("fiom", `FIOM, 1, "MenvcfgFIOM");
            if(FINAL_DATA_WIDTH == 64)
                r.add_stored_field("stce", 63, 1, "MenvcfgStce");
            else
            begin
                r = add_csr(menvcfgh, "menvcfgh");
                r.add_stored_field("stce", 31, 1, "MenvcfgStce");
            end
            r = add_csr(stimecmp, "stimecmp");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, $sformatf("Stimecmp[%0d:0]", FINAL_DATA_WIDTH-1));
            if(FINAL_DATA_WIDTH == 32)
            begin
                r = add_csr(stimecmph, "stimecmph");
                r.add_stored_field("value", 0, 32, "Stimecmp[63:32]");
            end
            r = add_csr(senvcfg,  "senvcfg");
            r.add_stored_field("fiom", `FIOM, 1, "SenvcfgFIOM");
            r = add_csr(mcounteren, "mcounteren");
            r.add_stored_field("value", 0, 3, "Mcounteren");
            r = add_csr(mtvec,    "mtvec");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Mtvec");
            r = add_csr(mscratch, "mscratch");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Mscratch");
            r = add_csr(mepc,     "mepc");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Mepc");
            r = add_csr(mcause,   "mcause");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Mcause");
            r = add_csr(mtval,    "mtval");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, "Mtval");
            r = add_csr(minstret, "minstret");
            r.add_stored_field("value", 0, FINAL_DATA_WIDTH, $sformatf("Minstret[%0d:0]", FINAL_DATA_WIDTH-1));
            for (int i = 0; i < PMP_ENTRIES; i++)
            begin
                r = add_csr(csr_index_t'(pmpaddr0+i), $sformatf("pmpaddr%0d", i));
                r.add_stored_field("address", 0, PMP_ADDR_W, $sformatf("PmpAddr[%0d]", i), i == 0 ? '1 : '0);
            end
            for (int first = 0; first < PMP_ENTRIES; first += FINAL_DATA_WIDTH/8)
            begin
                r = add_csr(csr_index_t'(pmpcfg0+first/4), $sformatf("pmpcfg%0d", first/4));
                for (int k = 0; k < FINAL_DATA_WIDTH/8; k++)
                    r.add_stored_field($sformatf("cfg%0d", first+k), 8*k, 8, $sformatf("PmpCfg[%0d]", first+k),
                                       first+k == 0 ? 8'h1F : '0);
            end
            foreach(regs[i])
                default_map.add_reg(regs[i], uvm_reg_addr_t'(i), "RW");
            add_hdl_path("csr_top.DUT");
        endfunction
    endclass

endpackage:csr_reg_block_pkg
