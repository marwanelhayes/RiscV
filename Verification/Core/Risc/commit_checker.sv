import uvm_pkg::*;
`include "uvm_macros.svh"
import shared_pkg::*;
import riscv_iss_pkg::*;
import tb_base_pkg::*;
import commit_coverage_pkg::*;

// Used by risc_top and soc_top via bind.
module commit_checker
#(
    parameter pma_map_t    MAP          = BENCH_MAP,
    parameter logic [63:0] RESET_VECTOR = BENCH_RESET_VECTOR
)
(
    input logic                        clk,
    input logic                        rst,

    input logic                        ExternalInterruptM,
    input logic                        TimerInterruptM,
    input logic                        SoftwareInterruptM,
    input logic                        SExternalInterruptM,
    input logic [63:0]                 MTime,

    input logic                        TrapIsSet,
    input logic                        TrapTakenM,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutPC,
    input logic [FINAL_DATA_WIDTH-1:0] CsrOutM,
    input logic [FINAL_DATA_WIDTH-1:0] MepcM,
    input logic [FINAL_DATA_WIDTH-1:0] McauseM,
    input logic [FINAL_DATA_WIDTH-1:0] MtvalM,
    input logic [FINAL_DATA_WIDTH-1:0] SepcM,
    input logic [FINAL_DATA_WIDTH-1:0] ScauseM,
    input logic [FINAL_DATA_WIDTH-1:0] StvalM,
    input priv_mode_t                  PrivModeM,
    input logic [4:0]                  FflagsM,
    input logic [1:0]                  MStatusFSM,

    input logic                        ValidM,
    input logic                        StallM,
    input logic                        MemWriteM,
    input logic [FINAL_DATA_WIDTH-1:0] ALUOutM,
    input logic [2:0]                  funct3M,
    input logic [FINAL_DATA_WIDTH-1:0] WriteDataM,
    input logic [FINAL_DATA_WIDTH-1:0] PCPlus4M,
    input logic                        IsCompressedM,
    input logic                        AmoM,
    input logic                        AtomicStoreM,
    input logic [FINAL_DATA_WIDTH-1:0] AtomicStoreDataM,
    input logic [63:0]                 FpStoreDataM,
    input logic                        DataWriteM = 1'b0,
    input logic [FINAL_DATA_WIDTH-1:0] DataWriteAddrM = '0,
    input logic [FINAL_DATA_WIDTH-1:0] DataWriteDataM = '0,
    input logic [FINAL_DATA_WIDTH/8-1:0] DataWriteByteEnM = '0,

    input logic                        ValidW,
    input logic                        StallW,
    input logic                        RegWriteW,
    input gpr_t                        RdW,
    input logic [FINAL_DATA_WIDTH-1:0] ResultW,
    input logic                        FPURegWriteW,
    input fpr_t                        RdFW,
    input logic [FINAL_FLP_WIDTH-1:0]  FPUOutW,

    input logic                        UcValid  = 1'b0,
    input logic                        UcWrite  = 1'b0,
    input logic [63:0]                 UcAddr   = '0,
    input logic [FINAL_DATA_WIDTH-1:0] UcRData  = '0,
    input logic [FINAL_DATA_WIDTH-1:0] UcWData  = '0,
    input logic [FINAL_DATA_WIDTH/8-1:0] UcByteEn = '0
);

    localparam int XL = FINAL_DATA_WIDTH;
    localparam logic [31:0] SELF_LOOP = 32'h0000_006F;
    localparam logic [31:0] READ_TIME  = 32'hC010_2???;
    localparam logic [31:0] READ_TIMEH = 32'hC810_2???;
    localparam bit          SOC       = (MAP != BENCH_MAP);

    typedef struct { int rd; logic [XL-1:0] val; xlen_t pc; } wr_t;
    typedef struct { int rd; logic [FINAL_FLP_WIDTH-1:0] val; xlen_t pc; } fwr_t;

    import "DPI-C" function int  spike_init(int xlen, string image, int unsigned mvendorid, string data_image);
    import "DPI-C" function void spike_reset();
    import "DPI-C" function void spike_step(input bit ext, input bit tmr, input bit sw, input bit sext,
        input longint unsigned csr_rdata, input longint unsigned mtime,
        output longint unsigned pc, output int unsigned insn, output bit trap, output bit interrupt,
        output longint unsigned cause, output longint unsigned tval,
        output bit rd_we, output int rd, output longint unsigned rd_val,
        output bit frd_we, output int frd, output longint unsigned frd_val,
        output bit st_we, output longint unsigned st_addr, output int st_size,
        output longint unsigned st_data, output longint unsigned next_pc);
    import "DPI-C" function void spike_soc(longint unsigned mem_base, int mem_log2, longint unsigned rom_base,
                                           int rom_log2, longint unsigned reset_pc);
    import "DPI-C" function void spike_device(longint unsigned base, int log2);
    import "DPI-C" function void spike_rom_word(int idx, int unsigned w);
    import "DPI-C" function void spike_mmio(input bit valid, input bit write, input longint unsigned addr,
                                            input longint unsigned rdata);

    localparam int SPIKE_MAX_ERRORS = 10;

    bit          use_spike;
    bit          trace;
    bit          spike_on;
    int unsigned spike_commits, spike_errors;

    riscv_iss    iss;
    wr_t         gpr_q[$];
    fwr_t        fpr_q[$];
    bit          AtomicSeen;
    logic [63:0] FsdBytes = '0;
    logic [7:0]  FsdMask = '0;
    logic [XL-1:0] AtomicData;
    iss_commit_t hist[$];
    bit          w_new;
    bit          check_trap_csrs;
    bit          check_priv;
    bit          done;
    bit          tohost_on;
    xlen_t       tohost_addr, tohost_val;
    int unsigned commits, traps, interrupts, errors, pmp_faults;
    int unsigned cause_n[int unsigned];
    int unsigned to_s_n;
    int unsigned pf_to_s_n;
    uvm_event    done_ev, final_ev;

    trap_cg      trap_cov = new();
    irq_cg       irq_cov  = new();
    time_cg      time_cov = new();
    bit          time_read;
    logic [63:0] time_last;

    bit          off = $test$plusargs("NO_COSIM");
    bit          open_end = $test$plusargs("UART_DONE");

    // Creates the ISS model and loads the program image unless checking is off.
    initial
    begin : init_blk
        if(off)
            disable init_blk;
        iss = new();
        iss.pma_map = MAP;
        iss.reset_pc = xlen_t'(RESET_VECTOR);
        iss.load_image(program_file("binary1.txt"));
        if(SOC)
        begin
            if(soc_rom_words.size() == 0)
                `uvm_fatal("ISS_CHK", "SoC map but no boot ROM words were published (soc_top)")
            iss.load_rom(soc_rom_words);
        end
        iss.reset();
        if(file_exists(program_file("dmem.hex")))
            iss.load_data(program_file("dmem.hex"));
        if(file_exists(program_file("tohost.txt")))
        begin
            int fd;
            fd = $fopen(program_file("tohost.txt"), "r");
            tohost_on = ($fscanf(fd, "%h", tohost_addr) == 1);
            $fclose(fd);
        end
        done_ev  = uvm_event_pool::get_global("ISS_DONE");
        final_ev = uvm_event_pool::get_global("ISS_FINAL");
        trace     = $test$plusargs("TRACE");
        use_spike = $test$plusargs("SPIKE");
        if(use_spike)
        begin
            if(SOC)
                spike_soc(MAP.MemBase, MAP.MemLog2, MAP.RomBase, MAP.RomLog2, RESET_VECTOR);
            if(spike_init(XL, program_file("binary1.txt"), MVENDORID_VALUE, program_file("dmem.hex")) != 0)
                `uvm_fatal("SPIKE_CHK", "spike_init failed")
            if(SOC)
            begin
                foreach(SOC_DEV_BASE[d])
                    spike_device(64'(SOC_DEV_BASE[d]), SOC_DEV_LOG2[d]);
                foreach(soc_rom_words[i])
                    spike_rom_word(i, soc_rom_words[i]);
            end
            spike_reset();
            spike_on = 1;
        end
        final_ev.wait_trigger();
        if(!open_end && (gpr_q.size() || fpr_q.size()))
            `uvm_error("ISS_CHK", $sformatf("expected writes never seen: %0d integer, %0d FP",
                                            gpr_q.size(), fpr_q.size()))
        if(commits == 0)
            `uvm_error("ISS_CHK", "no instruction was committed")
        if(!done)
        begin
            if(!open_end)
                `uvm_error("ISS_CHK", SOC ? "the program never wrote the finisher" :
                                      tohost_on ? "the program never wrote tohost" : "the program never reached its end (self-loop)")
        end
        else if(tohost_on)
        begin
            if(tohost_val == 1)
                `uvm_info("COMPLIANCE", "PASS: the test wrote tohost = 1", UVM_LOW)
            else
                `uvm_error("COMPLIANCE", $sformatf("FAIL: test case %0d failed (tohost = %h)", tohost_val >> 1, tohost_val))
        end
        begin
            string causes = "";
            foreach(cause_n[c]) causes = {causes, $sformatf(" cause[%0d]=%0d", c, cause_n[c])};
            `uvm_info("ISS_CHK", $sformatf("summary: %0d commits, %0d traps, %0d interrupts, %0d mismatches,%s to_s=%0d pf_to_s=%0d pmp_faults=%0d",
                                           commits, traps, interrupts, errors, causes, to_s_n, pf_to_s_n, pmp_faults), UVM_LOW)
        end
        if(use_spike)
        begin
            if(spike_commits == 0)
                `uvm_error("SPIKE_CHK", "no commit was compared against Spike")
            `uvm_info("SPIKE_CHK", $sformatf("summary: %0d commits compared with Spike, %0d mismatches%s",
                                             spike_commits, spike_errors, spike_on ? "" : " (comparison stopped)"), UVM_LOW)
        end
    end

    // Returns true when the named file can be opened.
    function automatic bit file_exists(string path);
        int fd = $fopen(path, "r");
        if(fd != 0)
            $fclose(fd);
        return fd != 0;
    endfunction

    // Formats one ISS commit record as text.
    function automatic string fmt(iss_commit_t c);
        return $sformatf("pc=%h insn=%h trap=%0d cause=%h rd_we=%0d x%0d=%h frd_we=%0d f%0d=%h st=%0d next=%h",
                         c.pc, c.insn, c.trap, c.cause, c.rd_we, c.rd, c.rd_val,
                         c.frd_we, c.frd, c.frd_val, c.st_we, c.next_pc);
    endfunction

    // Counts a checker error and reports it with the recent commit history.
    function automatic void fail(string what);
        string ctx = "";
        errors++;
        foreach (hist[i]) ctx = {ctx, "\n    ", fmt(hist[i])};
        `uvm_error("ISS_CHK", $sformatf("%s\n  last ISS commits (oldest first):%s", what, ctx))
    endfunction

    // Samples each pending interrupt with its outcome; called before the ISS step, which changes the state.
    function automatic void cover_irqs(bit ext, bit tmr, bit sw, bit sext, logic [63:0] mtime);
        int    taken;
        xlen_t pend, en, deleg;
        iss.mtime = mtime;
        taken = iss.irq_code(ext, tmr, sw, sext);
        pend  = iss.mip_value();
        en    = iss.mie_value();
        deleg = iss.deleg_mask();
        for(int c = 1; c < 12; c += 2)
            if(pend[c])
                irq_cov.sample(c, iss.priv, deleg[c], deleg[c] ? iss.mstatus_sie : iss.mstatus_mie,
                               !en[c]                                                             ? IRQ_MIE_OFF :
                               (taken == c)                                                       ? IRQ_TAKEN :
                               (deleg[c] && (iss.priv == 2'b11))                                  ? IRQ_HELD_IN_M :
                               (deleg[c] ? (iss.priv == 2'b01) && !iss.mstatus_sie
                                         : (iss.priv == 2'b11) && !iss.mstatus_mie)               ? IRQ_XIE_OFF : IRQ_LOST);
    endfunction

    // Steps Spike with the inputs the ISS used and compares the two commit records.
    function automatic void spike_check(iss_commit_t r, bit ext, bit tmr, bit sw, bit sext, logic [XL-1:0] csr_rdata,
                                        logic [63:0] mtime);
        iss_commit_t s;
        longint unsigned pc, cause, tval, rd_val, st_addr, st_data, next_pc;
        int unsigned     insn;
        longint unsigned frd_val;
        bit              trap, intr, rd_we, frd_we, st_we;
        int              rd, frd, st_size;
        logic [63:0]     st_mask;
        string           diff;

        spike_step(ext, tmr, sw, sext, 64'(csr_rdata), mtime, pc, insn, trap, intr, cause, tval,
                   rd_we, rd, rd_val, frd_we, frd, frd_val, st_we, st_addr, st_size, st_data, next_pc);
        spike_commits++;
        s = '{default:0};
        s.pc = xlen_t'(pc);
        s.insn = insn;
        s.trap = trap;
        s.interrupt = intr;
        s.cause = xlen_t'(cause);
        s.tval = xlen_t'(tval);
        s.rd_we = rd_we;
        s.rd = rd;
        s.rd_val = xlen_t'(rd_val);
        s.frd_we = frd_we;
        s.frd = frd;
        s.frd_val = frd_val;
        s.st_we = st_we;
        s.st_addr = xlen_t'(st_addr);
        s.st_size = st_size;
        s.st_data = st_data;
        s.next_pc = xlen_t'(next_pc);

        diff = "";
        if((s.pc !== r.pc) || (s.insn !== r.insn))
            diff = {diff, " pc/insn"};
        if(s.trap != r.trap)
            diff = {diff, " trap"};
        else if(r.trap)
        begin
            if((s.cause !== r.cause) || (s.interrupt != r.interrupt))
                diff = {diff, " cause"};
            if(s.tval !== r.tval)
                diff = {diff, " tval"};
        end
        else
        begin
            if((r.rd_we && r.rd != 0) != s.rd_we)
                diff = {diff, " rd_we"};
            else if(s.rd_we && ((s.rd != r.rd) || (s.rd_val !== r.rd_val)))
                diff = {diff, " rd"};
            if(s.frd_we != r.frd_we)
                diff = {diff, " frd_we"};
            else if(s.frd_we && ((s.frd != r.frd) || (s.frd_val !== r.frd_val)))
                diff = {diff, " frd"};
            if(s.st_we != r.st_we)
                diff = {diff, " st_we"};
            else if(s.st_we)
            begin
                st_mask = (s.st_size >= 8) ? '1 : ((64'(1) << (8*s.st_size)) - 1);
                if((s.st_addr !== r.st_addr) || (s.st_size != r.st_size) ||
                   ((s.st_data & st_mask) !== (r.st_data & st_mask)))
                    diff = {diff, " store"};
            end
        end
        if(s.next_pc !== r.next_pc)
            diff = {diff, " next_pc"};

        if(diff != "")
        begin
            spike_errors++;
            `uvm_error("SPIKE_CHK", $sformatf("ISS and Spike disagree on%s\n    ISS  : %s\n    Spike: %s",
                                              diff, fmt(r), fmt(s)))
            if(spike_errors == SPIKE_MAX_ERRORS)
            begin
                spike_on = 0;
                `uvm_info("SPIKE_CHK", $sformatf("Spike comparison stopped after %0d mismatches", spike_errors), UVM_LOW)
            end
        end
    endfunction

    // Resets the checker state on reset and compares each retired instruction against the ISS.
    always @(negedge clk or negedge rst) if(!off)
    begin
        if(!rst)
        begin
            iss.reset();
            if(use_spike)
                spike_reset();
            gpr_q.delete();
            fpr_q.delete();
            hist.delete();
            AtomicSeen = 0;
            time_read = 0;
            w_new = 0;
            check_trap_csrs = 0;
            check_priv = 0;
        end
        else
        begin

            if(check_trap_csrs)
            begin
                if(iss.last_trap_to_s)
                begin
                    if((SepcM !== iss.sepc) || (ScauseM !== iss.scause) || (StvalM !== iss.stval))
                        fail($sformatf("trap CSRs: DUT sepc=%h scause=%h stval=%h, ISS sepc=%h scause=%h stval=%h",
                                       SepcM, ScauseM, StvalM, iss.sepc, iss.scause, iss.stval));
                end
                else if((MepcM !== iss.mepc) || (McauseM !== iss.mcause) || (MtvalM !== iss.mtval))
                    fail($sformatf("trap CSRs: DUT mepc=%h mcause=%h mtval=%h, ISS mepc=%h mcause=%h mtval=%h",
                                   MepcM, McauseM, MtvalM, iss.mepc, iss.mcause, iss.mtval));
                check_trap_csrs = 0;
            end
            if(check_priv)
            begin
                if(PrivModeM !== iss.priv)
                    fail($sformatf("privilege mode: DUT %0d ISS %0d", PrivModeM, iss.priv));
                if(FflagsM !== iss.fflags)
                    fail($sformatf("fflags: DUT %b ISS %b", FflagsM, iss.fflags));
                if(MStatusFSM !== iss.mstatus_fs)
                    fail($sformatf("mstatus.FS: DUT %0d ISS %0d", MStatusFSM, iss.mstatus_fs));
                check_priv = 0;
            end

            if(w_new && ValidW)
            begin
                if(RegWriteW && (RdW != zero))
                begin
                    if(gpr_q.size() == 0)
                    begin
                        if(!done)
                            fail($sformatf("DUT writes x%0d=%h but the ISS expected no integer write", RdW, ResultW));
                    end
                    else
                    begin
                        wr_t e;
                        e = gpr_q.pop_front();
                        if((e.rd != int'(RdW)) || (e.val !== ResultW))
                            fail($sformatf("integer write mismatch (pc %h): DUT x%0d=%h ISS x%0d=%h",
                                           e.pc, RdW, ResultW, e.rd, e.val));
                    end
                end
                if(FPURegWriteW)
                begin
                    if(fpr_q.size() == 0)
                    begin
                        if(!done)
                            fail($sformatf("DUT writes f%0d=%h but the ISS expected no FP write", RdFW, FPUOutW));
                    end
                    else
                    begin
                        fwr_t e;
                        e = fpr_q.pop_front();
                        if((e.rd != int'(RdFW)) || (e.val !== FPUOutW))
                            fail($sformatf("FP write mismatch (pc %h): DUT f%0d=%h ISS f%0d=%h",
                                           e.pc, RdFW, FPUOutW, e.rd, e.val));
                    end
                end
            end

            if(AtomicStoreM)
            begin
                if(AtomicSeen)
                    fail("atomic instruction wrote the cache twice");
                AtomicSeen = 1;
                AtomicData = AtomicStoreDataM;
            end

            if(DataWriteM)
            begin
                for(int b = 0; b < XL/8; b++)
                begin
                    int off;
                    off = int'(longint'(DataWriteAddrM & ~FINAL_DATA_WIDTH'(XL/8 - 1)) - longint'(ALUOutM)) + b;
                    if(DataWriteByteEnM[b] && (off >= 0) && (off < 8))
                    begin
                        FsdBytes[8*off +: 8] = DataWriteDataM[8*b +: 8];
                        FsdMask[off] = 1'b1;
                    end
                end
            end

            if(ValidM && !StallM && !done)
            begin
                iss_commit_t r;
                logic [XL-1:0] dut_pc, mask, data;
                logic dut_store;
                logic [1:0] mode;
                int size;
                dut_pc = PCPlus4M - (IsCompressedM ? XL'(2) : XL'(4));
                iss.set_mmio(UcValid, UcWrite, UcAddr, UcRData, UcWData, UcByteEn);
                mode = iss.priv;
                cover_irqs(ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, SExternalInterruptM, MTime);
                r = iss.step(ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, CsrOutM, MTime, SExternalInterruptM);
                if(trace)
                    $display("[TRACE] %s", fmt(r));
                if(spike_on)
                begin
                    if(SOC)
                        spike_mmio(UcValid, UcWrite, UcAddr, 64'(UcRData));
                    spike_check(r, ExternalInterruptM, TimerInterruptM, SoftwareInterruptM, SExternalInterruptM, CsrOutM, MTime);
                end
                if(r.trap && !r.interrupt)
                    trap_cov.sample(mode, int'(r.cause), r.to_s);
                if(!r.trap && (r.insn inside {READ_TIME, READ_TIMEH}))
                begin
                    if(time_read)
                        time_cov.sample(time_last, MTime);
                    time_read = 1;
                    time_last = MTime;
                end
                commits++;
                check_priv = 1;
                hist.push_back(r);
                if(hist.size() > 10)
                    void'(hist.pop_front());

                if(iss.uc_err != "")
                    fail($sformatf("pc %h: %s", r.pc, iss.uc_err));
                else if(UcValid && !iss.uc_used && !(r.trap && !r.interrupt && r.cause inside {5, 7}))
                    fail($sformatf("pc %h: DUT made an uncached access (write=%0d addr=%h) the ISS did not",
                                   r.pc, UcWrite, UcAddr));

                if(r.pc !== dut_pc)
                    fail($sformatf("PC mismatch: DUT executes %h, ISS executes %h", dut_pc, r.pc));
                else if(r.trap != TrapTakenM)
                    fail($sformatf("trap mismatch at pc %h: DUT trap=%0d ISS trap=%0d (ISS cause %h)",
                                   r.pc, TrapTakenM, r.trap, r.cause));
                else if(r.trap)
                begin
                    traps++;
                    if(r.interrupt)
                        interrupts++;
                    else if(cause_n.exists(int'(r.cause)))
                        cause_n[int'(r.cause)]++;
                    else
                        cause_n[int'(r.cause)] = 1;
                    if(!r.interrupt && r.cause inside {1, 5, 7} && iss.pma_ok(r.tval, 0, 1'b0))
                        pmp_faults++;
                    if(r.to_s)
                        to_s_n++;
                    if(r.to_s && !r.interrupt && r.cause inside {12, 13, 15})
                        pf_to_s_n++;
                    check_trap_csrs = 1;
                    if(CsrOutPC !== r.next_pc)
                        fail($sformatf("trap vector mismatch at pc %h: DUT %h ISS %h", r.pc, CsrOutPC, r.next_pc));
                end
                else if(TrapIsSet && CsrOutPC !== r.next_pc)
                    fail($sformatf("return target mismatch at pc %h: DUT %h ISS %h", r.pc, CsrOutPC, r.next_pc));

                if(r.rd_we)
                    gpr_q.push_back('{r.rd, r.rd_val, r.pc});
                if(r.frd_we)
                    fpr_q.push_back('{r.frd, FINAL_FLP_WIDTH'(r.frd_val), r.pc});

                dut_store = (MemWriteM && !AmoM && !TrapTakenM) || AtomicSeen;
                if(dut_store !== r.st_we)
                    fail($sformatf("store enable mismatch at pc %h: DUT %b ISS %b", dut_pc, dut_store, r.st_we));
                else if(dut_store)
                begin
                    size = 1 << funct3M[1:0];
                    mask = (size == XL/8) ? '1 : ((XL'(1) << (8*size)) - 1);
                    data = (AtomicSeen ? AtomicData : WriteDataM) & mask;
                    if((XL == 32) && (size == 8))
                    begin
                        if(ALUOutM !== r.st_addr || size != r.st_size || FsdMask !== 8'hFF || FsdBytes !== r.st_data ||
                           FpStoreDataM !== r.st_data)
                            fail($sformatf("FSD mismatch at pc %h: DUT [%h] size %0d writes %h (bytes %b) source %h, ISS [%h] size %0d data %h",
                                           dut_pc, ALUOutM, size, FsdBytes, FsdMask, FpStoreDataM, r.st_addr, r.st_size, r.st_data));
                    end
                    else if(ALUOutM !== r.st_addr || size != r.st_size || data !== r.st_data)
                        fail($sformatf("store mismatch at pc %h: DUT [%h] size %0d data %h, ISS [%h] size %0d data %h",
                                       dut_pc, ALUOutM, size, data, r.st_addr, r.st_size, r.st_data));
                end

                if(SOC && !r.trap && r.st_we && UcValid && UcWrite && (UcAddr == 64'(SOC_FINISHER_BASE)) &&
                   (r.st_size >= 4) && (r.st_data[15:0] inside {16'h5555, 16'h3333}))
                begin
                    done = 1;
                    `uvm_info("ISS_CHK", $sformatf("finisher write %h at pc %h: %0d commits, %0d traps (%0d interrupts)",
                                                   r.st_data, r.pc, commits, traps, interrupts), UVM_LOW)
                    done_ev.trigger();
                end
                else if(tohost_on && !r.trap && r.st_we && (r.st_addr == tohost_addr))
                begin
                    done = 1;
                    tohost_val = r.st_data;
                    `uvm_info("ISS_CHK", $sformatf("tohost = %h written at pc %h: %0d commits, %0d traps",
                                                   r.st_data, r.pc, commits, traps), UVM_LOW)
                    done_ev.trigger();
                end
                else if(!SOC && !tohost_on && !r.trap && (r.insn == SELF_LOOP))
                begin
                    done = 1;
                    `uvm_info("ISS_CHK", $sformatf("program end reached at pc %h: %0d commits, %0d traps (%0d interrupts)",
                                                   r.pc, commits, traps, interrupts), UVM_LOW)
                    done_ev.trigger();
                end
            end
            if(!StallM)
            begin
                AtomicSeen = 0;
                FsdBytes = '0;
                FsdMask = '0;
            end
            w_new = !StallW;
        end
    end

    // Checks that the commit controls are never unknown: the checker reads them with 2-state operators.
    a_commit_known: assert property (@(posedge clk) disable iff (!rst) !$isunknown({ValidM, StallM, TrapTakenM, TrapIsSet, StallW, ValidW}))
        else uvm_report_error("ISS_CHK", "unknown value on a commit control");
    // Covers a commit with known controls.
    a_commit_known_cover: cover property (@(posedge clk) disable iff (!rst) ValidM && !StallM && !$isunknown({TrapTakenM, TrapIsSet}));
    // Checks that a trap empties EX and MEM: no valid instruction is in MEM for the next two cycles.
    a_trap_empties: assert property (@(posedge clk) disable iff (!rst) TrapTakenM && !StallM |=> !ValidM ##1 !ValidM)
        else uvm_report_error("ISS_CHK", "a valid instruction followed the trapping one into MEM");
    // Covers a trap that empties the pipeline.
    a_trap_empties_cover: cover property (@(posedge clk) disable iff (!rst) TrapTakenM && !StallM |=> !ValidM ##1 !ValidM);

endmodule
