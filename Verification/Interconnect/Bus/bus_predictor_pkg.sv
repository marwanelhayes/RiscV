// =============================================================================
// bus_predictor_pkg.sv
// -----------------------------------------------------------------------------
// Reference model of the SoC bus, written from the SoC address map and AMBA AXI4, never from the RTL.
//
// Address map (QEMU virt):
//   boot ROM     0x0000_1000, 4 KiB     read-only, writes -> SLVERR
//   finisher     0x0010_0000, 4 KiB \
//   CLINT        0x0200_0000, 64 KiB |  I/O window [0x0010_0000, 0x1000_1000):
//   PLIC         0x0C00_0000, 64 MiB |  one APB device each; an address inside the
//   UART         0x1000_0000, 256 B  /  window that no device claims -> SLVERR
//   DRAM         0x8000_0000, 64 MiB    leaves the SoC (sparse RAM)
//   anywhere else                       DECERR
// Responses: a read gets ARLEN+1 beats, a write one response. A burst to an APB
// device (ARLEN/AWLEN != 0) gets SLVERR on every beat and no APB transfer.
//
// APB side (32-bit data, TB device models answer PSLVERR = 0):
//   - RV32: one transfer at the word address, the device word in the lane
//   - RV64 write: strobes cover both halves -> two transfers, low word first;
//     only the upper half -> one transfer at base + 4; only the lower half -> one
//     transfer at base. Strobes, data and offset are those of the half.
//   - RV64 read: size 8 -> two transfers; otherwise the half the address is in.
//     The lane that was not transferred reads 0.
//   - offset = byte address inside the device window (PADDR[1:0] = AXI address[1:0],
//     the UART picks byte registers by it), PSTRB = 0 on a read.
//
// State: byte-addressed DRAM, one word memory per device (TB register files,
// unwritten words read 0) and the ROM words from the spec.
// Read data of an error beat is not predicted (the item compare skips it).
// =============================================================================
package bus_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import bus_item_pkg::*;

    typedef enum {R_DRAM, R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_IO_GAP, R_HOLE} bus_region_t;
    typedef enum {HK_NONE, HK_LOW, HK_ROM_IO, HK_MID, HK_HIGH, HK_FIN_CLINT, HK_CLINT_PLIC, HK_UART_TAIL} hole_kind_t;

    localparam bit WIDE = (DW == 64);

    // Region of an address from the spec map
    function automatic bus_region_t region_of (bit [31:0] a);
        if (a >= 32'h0010_0000 && a < 32'h1000_1000)
        begin
            if (a[31:12] == 20'h00100)
                return R_FINISHER;
            if (a[31:16] == 16'h0200)
                return R_CLINT;
            if (a[31:26] == 6'h03)
                return R_PLIC;
            if (a[31:8] == 24'h100000)
                return R_UART;
            return R_IO_GAP;
        end
        if (a[31:12] == 20'h00001)
            return R_ROM;
        if (a[31:26] == 6'h20)
            return R_DRAM;
        return R_HOLE;
    endfunction:region_of

    // Which hole or I/O gap an address is in
    function automatic hole_kind_t hole_of (bit [31:0] a);
        case (region_of(a))
            R_IO_GAP:
            begin
                if (a < 32'h0200_0000)
                    return HK_FIN_CLINT;
                if (a < 32'h0C00_0000)
                    return HK_CLINT_PLIC;
                return HK_UART_TAIL;
            end
            R_HOLE:
            begin
                if (a < 32'h0000_1000)
                    return HK_LOW;
                if (a < 32'h0010_0000)
                    return HK_ROM_IO;
                if (a < 32'h8000_0000)
                    return HK_MID;
                return HK_HIGH;
            end
            default: return HK_NONE;
        endcase
    endfunction:hole_of

    // Boot ROM word from the spec (5 instructions, rest 0)
    function automatic bit [31:0] rom_word (int unsigned idx);
        case (idx)
            0: return 32'hf1402573;     // csrr  a0, mhartid
            1: return 32'h00000593;     // li    a1, 0
            2: return 32'h00100293;     // li    t0, 1
            3: return 32'h01f29293;     // slli  t0, t0, 31
            4: return 32'h00028067;     // jr    t0
            default: return 32'h0;
        endcase
    endfunction:rom_word

    // log2 of a device window: finisher 4 KiB, CLINT 64 KiB, PLIC 64 MiB, UART 256 B
    function automatic int unsigned window_log2 (bus_region_t r);
        case (r)
            R_FINISHER: return 12;
            R_CLINT:    return 16;
            R_PLIC:     return 26;
            default:    return 8;
        endcase
    endfunction:window_log2

    function automatic bit [1:0] dev_index (bus_region_t r);
        case (r)
            R_FINISHER: return 2'd0;
            R_CLINT:    return 2'd1;
            R_PLIC:     return 2'd2;
            default:    return 2'd3;
        endcase
    endfunction:dev_index

    class bus_predictor extends base_predictor #(bus_item);

        `uvm_component_utils(bus_predictor)

        function new (string name = "bus_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        bit [7:0]  dram   [bit [31:0]];      // byte-addressed DRAM
        bit [31:0] devmem [bit [33:0]];      // key {dev, word offset}

        // The map in this file is the spec's; shared_pkg (used by the RTL) must agree
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if (SOC_DRAM_BASE != 64'h8000_0000 || SOC_DRAM_LOG2 != 26 || SOC_ROM_BASE != 64'h1000 || SOC_ROM_LOG2 != 12 ||
                SOC_IO_BASE != 64'h0010_0000 || SOC_IO_LIMIT != 64'h1000_1000 || SOC_FINISHER_BASE != 32'h0010_0000 ||
                SOC_CLINT_BASE != 32'h0200_0000 || SOC_PLIC_BASE != 32'h0C00_0000 || SOC_UART_BASE != 32'h1000_0000)
                `uvm_error(get_type_name(), "shared_pkg SoC address constants differ from the spec map")
        endfunction:build_phase

        function bit [31:0] dev_word (bit [1:0] dev, bit [31:0] byte_off);
            bit [33:0] key = {dev, byte_off[31:2]};
            return devmem.exists(key) ? devmem[key] : 32'h0;
        endfunction:dev_word

        // Apply the byte strobes of one 32-bit word write
        function void dev_write (bit [1:0] dev, bit [31:0] byte_off, bit [31:0] data, bit [3:0] strb);
            bit [33:0] key = {dev, byte_off[31:2]};
            bit [31:0] w   = dev_word(dev, byte_off);
            for (int i = 0; i < 4; i++)
            begin
                if (strb[i])
                    w[8*i +: 8] = data[8*i +: 8];
            end
            devmem[key] = w;
        endfunction:dev_write

        function bit [DW-1:0] dram_word (bit [31:0] a);
            bit [31:0]   base = a & ~32'(DB - 1);
            bit [DW-1:0] w    = '0;
            for (int i = 0; i < DB; i++)
            begin
                if (dram.exists(base + 32'(i)))
                    w[8*i +: 8] = dram[base + 32'(i)];
            end
            return w;
        endfunction:dram_word

        function bit [DW-1:0] rom_beat (bit [31:0] a);
            bit          [DW-1:0] w     = '0;
            int unsigned          first = ((a & 32'hFFF) & ~32'(DB - 1)) >> 2;
            for (int i = 0; i < DW / 32; i++)
            begin
                w[32*i +: 32] = rom_word(first + i);
            end
            return w;
        endfunction:rom_beat

        // APB transfers of one single-beat access to a device; fills exp.apb, exp.rdata
        function void apb_beat (bus_item exp, bus_region_t reg_, bus_item t);
            bit [1:0]    dev      = dev_index(reg_);
            bit [31:0]   win_mask = 32'((64'd1 << window_log2(reg_)) - 1);
            bit [31:0]   base     = t.addr & ~32'(DB - 1); // beat base: word (RV32) or double-word (RV64)
            bit [63:0]   wd       = 64'(t.write ? t.wdata[0] : '0);
            bit [7:0]    ws       = 8'(t.write ? t.wstrb[0] : '0);
            bit          use_hi;
            bit          use_lo;
            bit [DW-1:0] rd       = '0;
            bus_apb_t    x;
            if (t.write)
            begin
                use_hi = WIDE && (|ws[7:4]);
                use_lo = !use_hi || (|ws[3:0]);
            end
            else
            begin
                use_hi = WIDE && (t.size == 3 || t.addr[2]);
                use_lo = !WIDE || (t.size == 3 || !t.addr[2]);
            end
            for (int h = 0; h < 2; h++)
            begin
                if ((h == 0 && use_lo) || (h == 1 && use_hi))
                begin
                    bit [31:0] a = base + 32'(4 * h);
                    x.dev = dev;
                    x.write = t.write;
                    x.off = 26'((a | 32'(t.addr[1:0])) & win_mask);   // byte offset: the UART selects byte registers by PADDR[2:0]
                    if (t.write)
                    begin
                        x.data = wd[32*h +: 32];
                        x.strb = ws[4*h +: 4];
                        dev_write(dev, a, x.data, x.strb);
                    end
                    else
                    begin
                        x.data = dev_word(dev, a);
                        x.strb = 4'h0;
                        rd[32*h +: 32] = x.data;
                    end
                    exp.apb.push_back(x);
                end
            end
            if (!t.write)
                exp.rdata.push_back(rd);
        endfunction:apb_beat

        virtual function void write (bus_item t);
            bus_item exp;
            bus_region_t reg_;
            bit [31:0] ba;
            exp = bus_item::type_id::create("exp");
            exp.copy_inputs(t);
            exp.clear_outputs();
            exp.rst = t.rst;
            if (t.rst)
            begin
                reg_ = region_of(t.addr);
                case (reg_)
                    R_DRAM:
                    begin
                        if (t.write)
                        begin
                            foreach (t.wdata[i])
                            begin
                                ba = t.beat_addr(i) & ~32'(DB - 1);
                                for (int j = 0; j < DB; j++)
                                begin
                                    if (t.wstrb[i][j])
                                        dram[ba + 32'(j)] = t.wdata[i][8*j +: 8];
                                end
                            end
                            exp.resp.push_back(AXI_OKAY);
                        end
                        else
                        begin
                            for (int i = 0; i <= t.len; i++)
                            begin
                                exp.resp.push_back(AXI_OKAY);
                                exp.rdata.push_back(dram_word(t.beat_addr(i)));
                            end
                        end
                    end
                    R_ROM:
                    begin
                        if (t.write)
                        begin
                            exp.resp.push_back(AXI_SLVERR);
                        end
                        else
                        begin
                            for (int i = 0; i <= t.len; i++)
                            begin
                                exp.resp.push_back(AXI_OKAY);
                                exp.rdata.push_back(rom_beat(t.beat_addr(i)));
                            end
                        end
                    end
                    R_FINISHER, R_CLINT, R_PLIC, R_UART:
                    begin
                        if (t.len != 0)
                        begin
                            error_resp(exp, t, AXI_SLVERR);
                        end
                        else
                        begin
                            exp.resp.push_back(AXI_OKAY);
                            apb_beat(exp, reg_, t);
                        end
                    end
                    R_IO_GAP: error_resp(exp, t, AXI_SLVERR);
                    default:  error_resp(exp, t, AXI_DECERR);
                endcase
            end
            exp_port.write(exp);
        endfunction:write

        // Error response: ARLEN+1 read beats (data not predicted) or one write response
        function void error_resp (bus_item exp, bus_item t, axi_resp_t r);
            if (t.write)
            begin
                exp.resp.push_back(r);
            end
            else
            begin
                for (int i = 0; i <= t.len; i++)
                begin
                    exp.resp.push_back(r);
                    exp.rdata.push_back('0);
                end
            end
        endfunction:error_resp

    endclass:bus_predictor

endpackage:bus_predictor_pkg
