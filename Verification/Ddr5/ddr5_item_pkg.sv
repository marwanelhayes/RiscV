// Used by the ddr5 agent, predictor, scoreboard, subscriber, sequences and ddr5_top.
package ddr5_item_pkg;

    timeunit 1ns;
    timeprecision 1ps;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import axi_item_pkg::*;
    import apb_item_pkg::*;
    import ddr5_tb_pkg::*;

    typedef enum {DI_CMD, DI_WORDS, DI_RESET, DI_TRAIN, DI_READ, DI_BRESP, DI_WBLOCK, DI_RBLOCK, DI_REG} ddr5_kind_t;

    typedef struct {
        bit        write;
        bit [25:0] block;
    } ddr5_push_t;

    ddr5_push_t   ddr5_pushed [$];
    bit           ddr5_push_log [$];
    longint       ddr5_write_times [$];
    int unsigned  ddr5_ref_count;
    int unsigned  ddr5_id_width = 4;
    longint       ddr5_dfi_cycle;
    int unsigned  ddr5_credits;
    bit           ddr5_req_full;
    bit           ddr5_req_empty;
    int unsigned  ddr5_axi_mhz = 400;
    int unsigned  ddr5_apb_mhz = 100;
    event         ddr5_free_tick;

    // Returns the present time in picoseconds.
    function automatic longint ddr5_ps ();
        return longint'($realtime * 1000.0);
    endfunction:ddr5_ps

    // Returns the number of controller clock edges so far; stopped clocks do not count.
    function automatic longint ddr5_cycle ();
        return ddr5_dfi_cycle;
    endfunction:ddr5_cycle

    // Used by the ddr5 sampler and predictor as one observed or expected event.
    class ddr5_item extends uvm_sequence_item;

        `uvm_object_utils(ddr5_item)

        // Constructs the item.
        function new (string name = "ddr5_item");
            super.new(name);
        endfunction:new

        ddr5_kind_t  kind;
        ddr5_cmd_t   cmd;
        bit [1:0]    bg;
        bit [1:0]    ba;
        bit [15:0]   row;
        bit [5:0]    col;
        bit          ap;
        bit          wr_p;
        bit [7:0]    mra;
        bit [7:0]    op;
        int unsigned phase;
        longint      cyc;
        longint      cyc2;
        bit [255:0]  data;
        bit [31:0]   mask;
        bit [25:0]   block;
        bit          train_req;
        bit          train_done;
        bit          train_stage;
        axi_item     axi;
        apb_item     apb;
        bit [1:0]    exp_resp;
        bit          exp_err;
        bit [31:0]   exp_data;
        int unsigned pushed;
        int unsigned blocks;
        bit [255:0]  ok_vals [int unsigned];

        // Returns the item as a string.
        virtual function string convert2str ();
            return $sformatf("%s %s bg=%0d ba=%0d row=%0h col=%0h block=%0h mask=%0h mra=%0d op=%0h cyc=%0d",
                             kind.name(), cmd.name(), bg, ba, row, col, block, mask, mra, op, cyc);
        endfunction:convert2str

    endclass:ddr5_item

endpackage:ddr5_item_pkg
