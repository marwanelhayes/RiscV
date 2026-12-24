import shared_pkg::*;
import soc_item_pkg::*;

// Instantiated in soc_top as intf: the passive tap of the chip, it turns pins and commits into events.
interface soc_interface
(
    input bit clk
);
    logic               rst;
    logic               SimFinish;
    logic               SimPass;
    logic [15:0]        SimCode;
    logic [63:0]        Minstret;

    logic [7:0]         TxByte;
    logic               TxValid;
    logic [4:0]         Levels;

    logic               Commit;
    logic [63:0]        PcM;
    soc_access_t        Access;
    logic [63:0]        Addr;
    logic [3:0]         Size;
    logic [31:0]        WData;
    priv_mode_t         Priv;
    priv_mode_t         DataMode;
    logic               Trap;
    logic               Interrupt;
    logic               ToS;
    logic [4:0]         Cause;
    logic [5:0]         StatusBits;

    bit                 enable;
    logic [4:0]         last_levels;
    bit                 in_reset;
    soc_item            events [$];

    clocking pck @(posedge clk);
        default input #1step;
        input rst, SimFinish, SimPass, SimCode, Minstret, TxByte, TxValid, Levels, Commit, PcM, Access, Addr, Size, WData;
        input Priv, DataMode, Trap, Interrupt, ToS, Cause, StatusBits;
    endclocking:pck

    // Appends one event of a kind with its value and the present commit fields.
    function automatic void push (soc_event_t kind, logic [31:0] value);
        soc_item it = soc_item::type_id::create("it");
        it.Event = kind;
        it.Value = value;
        it.Stamp = $realtime;
        it.Access = pck.Access;
        it.Pc = pck.PcM;
        it.Addr = pck.Addr;
        it.Size = pck.Size;
        it.Priv = pck.Priv;
        it.DataMode = pck.DataMode;
        it.Trap = pck.Trap;
        it.Interrupt = pck.Interrupt;
        it.ToS = pck.ToS;
        it.Cause = pck.Cause;
        {it.Sum, it.Mxr, it.Mprv, it.Tvm, it.Tsr, it.Tw} = pck.StatusBits;
        events.push_back(it);
    endfunction:push

    // Turns reset, interrupt level changes, transmitted bytes, commits and the finisher into events.
    always @(pck)
    begin
        if(enable)
        begin
            if(pck.rst !== 1'b1)
            begin
                if(!in_reset)
                    push(EV_RESET, '0);
                in_reset = 1;
                last_levels = '0;
            end
            else
            begin
                in_reset = 0;
                for(int i = 0; i < 5; i++)
                    if(pck.Levels[i] !== last_levels[i])
                        push(soc_event_t'(EV_SOFT + i), 32'(pck.Levels[i]));
                last_levels = pck.Levels;
                if(pck.TxValid === 1'b1)
                    push(EV_TX, 32'(pck.TxByte));
                if(pck.Commit === 1'b1)
                    push(EV_COMMIT, pck.WData);
                if(pck.SimFinish === 1'b1)
                    push(EV_FINISH, {pck.SimCode, 15'b0, pck.SimPass});
            end
        end
    end

    // Waits for the next event and returns it.
    task intf2mon (soc_item mon);
        wait (events.size() != 0);
        mon.copy(events.pop_front());
    endtask:intf2mon

endinterface:soc_interface
