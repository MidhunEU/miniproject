`timescale 1ns/1ps
// tb_ntt_top.v - full 256-pt forward NTT (+ inverse NTT roundtrip) vs model.py hex.
// Behavior sim: TB pokes dut.ram[] with ntt_random_in.hex, compares to ntt_random_exp.hex,
// then pokes ntt_random_exp.hex back and checks the INTT roundtrip returns vin.
// Netlist sim (compile with -d NETLIST_SIM): no backdoor access - RAM is preloaded
// by synthesis init (RAM_INIT define + ram_init.hex); forward outputs checked via rd_addr/rd_data port.
// Flow: copy ntt_random_in.hex, ntt_random_exp.hex, zeta_rom.hex into run dir.
module tb_ntt_top;
`ifdef NETLIST_SIM
    localparam RD_DLY = 25;   // let the SDF-annotated read mux settle (> 1 clk)
`else
    localparam RD_DLY = 1;
`endif
    reg clk=0, rst=1;
    always #10 clk=~clk;   // 20 ns period = 50 MHz, matches ntt.xdc
    reg start=0, mode_ct=1;
    wire done, trig;
    wire [31:0] cycles;
    reg [7:0] rd_addr=0;
    wire [11:0] rd_data;
    ntt_top dut (.clk(clk),.rst(rst),.start(start),.mode_ct(mode_ct),.done(done),.trig(trig),.cycles(cycles),.rd_addr(rd_addr),.rd_data(rd_data));
    reg [11:0] vin [0:255];
    reg [11:0] vexp [0:255];
    integer i, k, fwd_fails=0, inv_fails=0, rdfails=0;
    task run_ntt;
        input mode;
        begin
            mode_ct=mode;
            @(posedge clk); start=1; @(posedge clk); start=0;
            wait(done==1); @(posedge clk);
        end
    endtask
    initial begin
        $readmemh("ntt_random_in.hex", vin);
        $readmemh("ntt_random_exp.hex", vexp);
        repeat(4) @(posedge clk);
`ifdef NETLIST_SIM
        // keep rst until glbl GSR releases (100 ns)
        repeat(30) @(posedge clk);
`endif
        rst=0; @(posedge clk);
`ifndef NETLIST_SIM
        // behavioral: backdoor-poke input RAM
        for (i=0;i<256;i=i+1) dut.ram[i]=vin[i];
`endif
        // ---------- forward NTT ----------
        run_ntt(1);
        $display("NTT fwd done at %0t, cycles=%0d trig=%0b", $time, cycles, trig);
`ifndef NETLIST_SIM
        for (i=0;i<256;i=i+1) begin
            if (dut.ram[i]!==vexp[i]) begin
                if (fwd_fails<8) $display("FWD_MISMATCH [%0d] got %0h exp %0h", i, dut.ram[i], vexp[i]);
                fwd_fails=fwd_fails+1;
            end
        end
        if (fwd_fails==0) $display("TB_NTT_TOP PASS: 256/256 fwd match, cycles=%0d", cycles);
        else $display("TB_NTT_TOP FAILS=%0d/256 fwd", fwd_fails);
`endif

        // ---------- output readout through port (both sims; board path) ----------
        // behavioral: ram holds the forward output; netlist: only this port is readable
        for (k=0;k<256;k=k+1) begin
            rd_addr = k; #RD_DLY;
            if (rd_data!==vexp[k]) begin
                if (rdfails<8) $display("RD_MISMATCH [%0d] port %0h exp %0h", k, rd_data, vexp[k]);
                rdfails=rdfails+1;
            end
        end
        if (rdfails==0) $display("TB_RD_PORT PASS: 256/256 via rd_data");
        else $display("TB_RD_PORT FAILS=%0d/256", rdfails);
`ifdef NETLIST_SIM
        if (rdfails==0) $display("TB_NTT_TOP NETLIST PASS: 256/256 via port, cycles=%0d", cycles);
        else $display("TB_NTT_TOP NETLIST FAILS=%0d/256", rdfails);
`endif
        // ---------- inverse NTT roundtrip (behavioral only) ----------
`ifndef NETLIST_SIM
        for (i=0;i<256;i=i+1) dut.ram[i]=vexp[i];
        run_ntt(0);
        $display("INTT inv done");
        for (i=0;i<256;i=i+1) begin
            if (dut.ram[i]!==vin[i]) begin
                if (inv_fails<8) $display("INV_MISMATCH [%0d] got %0h exp %0h", i, dut.ram[i], vin[i]);
                inv_fails=inv_fails+1;
            end
        end
        if (inv_fails==0) $display("TB_INVTT_TOP PASS: 256/256 inv roundtrip match");
        else $display("TB_INVTT_TOP FAILS=%0d/256 inv", inv_fails);
`endif
        $finish;
    end
    initial begin #2000000; $display("TIMEOUT"); $finish; end
endmodule
