// Used by bus_env_pkg and bus_subscriber_pkg.
package bus_predictor_pkg;

    import uvm_pkg::*;
    import tb_base_pkg::*;
    `include "uvm_macros.svh"
    import shared_pkg::*;
    import bus_item_pkg::*;

    typedef enum {R_DRAM, R_ROM, R_FINISHER, R_CLINT, R_PLIC, R_UART, R_IO_GAP, R_HOLE} bus_region_t;
    typedef enum {HK_NONE, HK_LOW, HK_ROM_IO, HK_MID, HK_HIGH, HK_FIN_CLINT, HK_CLINT_PLIC, HK_UART_TAIL} hole_kind_t;

    localparam bit WIDE = (DW == 64);

    // Returns the DRAM model response for a beat address: row [11:4] equal to 8'hEE gives SLVERR and 8'hDD gives DECERR.
    function automatic axi_resp_t dram_resp (bit [31:0] a);
        if (ram_err_mode)
        begin
            if (a[11:4] == 8'hEE)
                return AXI_SLVERR;
            if (a[11:4] == 8'hDD)
                return AXI_DECERR;
        end
        return AXI_OKAY;
    endfunction:dram_resp

    // Returns the memory map region of an address.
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

    // Returns the kind of hole or I/O gap an address lies in.
    function automatic hole_kind_t hole_of (bit [31:0] a);
        // Selects the hole kind by region and address.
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

    // Returns the boot ROM word at an index.
    function automatic bit [31:0] rom_word (int unsigned idx);
        // Selects the ROM word by index.
        case (idx)
            0: return 32'hf1402573;
            1: return 32'h00000593;
            2: return 32'h00100293;
            3: return 32'h01f29293;
            4: return 32'h00028067;
            default: return 32'h0;
        endcase
    endfunction:rom_word

    // Returns the log2 of the window size of a device region.
    function automatic int unsigned window_log2 (bus_region_t r);
        // Selects the window size by region.
        case (r)
            R_FINISHER: return 12;
            R_CLINT:    return 16;
            R_PLIC:     return 26;
            default:    return 8;
        endcase
    endfunction:window_log2

    // Returns the APB device index of a device region.
    function automatic bit [1:0] dev_index (bus_region_t r);
        // Selects the device index by region.
        case (r)
            R_FINISHER: return 2'd0;
            R_CLINT:    return 2'd1;
            R_PLIC:     return 2'd2;
            default:    return 2'd3;
        endcase
    endfunction:dev_index

    // Used by bus_env.
    class bus_predictor extends base_predictor #(bus_item);

        `uvm_component_utils(bus_predictor)

        // Constructs the bus_predictor.
        function new (string name = "bus_predictor", uvm_component parent = null);
            super.new(name, parent);
        endfunction:new

        bit [7:0]  dram   [bit [31:0]];
        bit [31:0] devmem [bit [33:0]];

        // Reports an error if the shared_pkg SoC address constants differ from the map of this file.
        virtual function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            if (SOC_DRAM_BASE != 64'h8000_0000 || SOC_DRAM_LOG2 != 26 || SOC_ROM_BASE != 64'h1000 || SOC_ROM_LOG2 != 12 ||
                SOC_IO_BASE != 64'h0010_0000 || SOC_IO_LIMIT != 64'h1000_1000 || SOC_FINISHER_BASE != 32'h0010_0000 ||
                SOC_CLINT_BASE != 32'h0200_0000 || SOC_PLIC_BASE != 32'h0C00_0000 || SOC_UART_BASE != 32'h1000_0000)
                `uvm_error(get_type_name(), "shared_pkg SoC address constants differ from the spec map")
        endfunction:build_phase

        // Returns the stored 32-bit word of a device at a byte offset.
        function bit [31:0] dev_word (bit [1:0] dev, bit [31:0] byte_off);
            bit [33:0] key = {dev, byte_off[31:2]};
            return devmem.exists(key) ? devmem[key] : 32'h0;
        endfunction:dev_word

        // Applies the byte strobes of one 32-bit word write to the device model.
        function void dev_write (bit [1:0] dev, bit [31:0] byte_off, bit [31:0] data, bit [3:0] strb);
            bit [33:0] key = {dev, byte_off[31:2]};
            bit [31:0] w = dev_word(dev, byte_off);
            for (int i = 0; i < 4; i++)
            begin
                if (strb[i])
                    w[8*i +: 8] = data[8*i +: 8];
            end
            devmem[key] = w;
        endfunction:dev_write

        // Returns the DRAM data word that contains an address.
        function bit [DW-1:0] dram_word (bit [31:0] a);
            bit [31:0] base = a & ~32'(DB - 1);
            bit [DW-1:0] w = '0;
            for (int i = 0; i < DB; i++)
            begin
                if (dram.exists(base + 32'(i)))
                    w[8*i +: 8] = dram[base + 32'(i)];
            end
            return w;
        endfunction:dram_word

        // Returns the boot ROM data beat that contains an address.
        function bit [DW-1:0] rom_beat (bit [31:0] a);
            bit [DW-1:0] w = '0;
            int unsigned first = ((a & 32'hFFF) & ~32'(DB - 1)) >> 2;
            for (int i = 0; i < DW / 32; i++)
            begin
                w[32*i +: 32] = rom_word(first + i);
            end
            return w;
        endfunction:rom_beat

        // Builds the expected APB transfers and read data of one single-beat device access.
        function void apb_beat (bus_item exp, bus_region_t reg_, bus_item t);
            bit [1:0]    dev = dev_index(reg_);
            bit [31:0]   win_mask = 32'((64'd1 << window_log2(reg_)) - 1);
            bit [31:0]   base = t.addr & ~32'(DB - 1);
            bit [63:0]   wd = 64'(t.write ? t.wdata[0] : '0);
            bit [7:0]    ws = 8'(t.write ? t.wstrb[0] : '0);
            bit          use_hi;
            bit          use_lo;
            bit [DW-1:0] rd = '0;
            bit          err = 1'b0;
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
                    x.split = use_lo && use_hi;
                    x.off = 26'((a | 32'(t.addr[1:0])) & win_mask);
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
                    err |= apb_slverr(x.off);
                end
            end
            if (err)
                exp.resp[0] = AXI_SLVERR;
            if (!t.write)
            begin
                if (err)
                    exp.rdata.push_back('0);
                else
                    exp.rdata.push_back(rd);
            end
        endfunction:apb_beat

        // Predicts the expected item for a bus item and sends it to the analysis port.
        virtual function void write (bus_item t);
            bus_item exp;
            bus_region_t reg_;
            bit [31:0] ba;
            axi_resp_t wr_resp;
            axi_resp_t beat_resp;
            exp = bus_item::type_id::create("exp");
            exp.copy_inputs(t);
            exp.clear_outputs();
            exp.rst = t.rst;
            if (t.rst)
            begin
                reg_ = region_of(t.addr);
                // Selects the expected result by region of the address.
                case (reg_)
                    R_DRAM:
                    begin
                        if (t.write)
                        begin
                            wr_resp = AXI_OKAY;
                            foreach (t.wdata[i])
                            begin
                                beat_resp = dram_resp(t.beat_addr(i));
                                if (beat_resp == AXI_DECERR || (beat_resp == AXI_SLVERR && wr_resp == AXI_OKAY))
                                    wr_resp = beat_resp;
                                ba = t.beat_addr(i) & ~32'(DB - 1);
                                for (int j = 0; j < DB; j++)
                                begin
                                    if (t.wstrb[i][j] && beat_resp == AXI_OKAY)
                                        dram[ba + 32'(j)] = t.wdata[i][8*j +: 8];
                                end
                            end
                            exp.resp.push_back(wr_resp);
                        end
                        else
                        begin
                            for (int i = 0; i <= t.len; i++)
                            begin
                                exp.resp.push_back(dram_resp(t.beat_addr(i)));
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
                    R_IO_GAP: error_resp(exp, t, AXI_DECERR);
                    default:  error_resp(exp, t, AXI_DECERR);
                endcase
            end
            exp_port.write(exp);
        endfunction:write

        // Builds the expected error response: ARLEN+1 read beats without data, or one write response.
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
