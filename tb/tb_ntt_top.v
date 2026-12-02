`timescale 1ns/1ps
// tb_ntt_top.v - full 256-pt forward NTT (+ inverse NTT roundtrip) vs model.py hex.
// Behavior sim: TB loads ntt_random_in.hex through the wr_en/wr_addr/wr_data port
// (no hierarchical poke), compares to ntt_random_exp.hex, then loads
// ntt_random_exp.hex the same way and checks the INTT roundtrip returns vin.
// Netlist sim (compile with -d NETLIST_SIM): no backdoor access - RAM is preloaded
// by synthesis init (RAM_INIT define + ram_init.hex); forward outputs checked via rd_addr/rd_data port.
// Flow: copy ntt_random_in.hex, ntt_random_exp.hex, zeta_rom.hex into run dir.
module tb_ntt_top;
`ifdef NETLIST_SIM
    // rd_addr -> rd_data is an unconstrained 256:1 mux measured at 29.3 ns on the
    // routed design (doc/readout_path.rpt), so 25 ns deliberately samples the
    // PREVIOUS address in an SDF run. The unannotated gate-level run is the one
    // that passes 256/256 and supplies SAIF activity; register the port in a
    // board wrapper before sampling it at 50 MHz.
    localparam RD_DLY = 25;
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
    reg wr_en=0;
    reg [7:0] wr_addr=0;
    reg [11:0] wr_data=0;
    ntt_top dut (
        .clk(clk),.rst(rst),.start(start),.mode_ct(mode_ct),
        .done(done),.trig(trig),.cycles(cycles),
        .wr_en(wr_en),.wr_addr(wr_addr),.wr_data(wr_data),
        .rd_addr(rd_addr),.rd_data(rd_data)
    );
    reg [11:0] vin [0:255];
    reg [11:0] vexp [0:255];
    integer i, k, fwd_fails=0, inv_fails=0, rdfails=0, cyc_fails=0;
    // The cycle count is a published number (T = 925/Fmax), so it is asserted
    // here rather than typed into collect.py and believed.
    task run_ntt;
        input mode;
        begin
            mode_ct=mode;
            @(posedge clk); start<=1; @(posedge clk); start<=0;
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
        // test dynamic loading through the runtime write port
        for (i=0;i<256;i=i+1) begin
            @(posedge clk);
            wr_en <= 1; wr_addr <= i[7:0]; wr_data <= vin[i];
        end
        @(posedge clk); wr_en <= 0;
`endif
        // ---------- forward NTT ----------
        run_ntt(1);
        $display("NTT fwd done at %0t, cycles=%0d trig=%0b", $time, cycles, trig);
        if (cycles !== 925) begin
            $display("TB_NTT_TOP CYCLES FAIL: forward NTT took %0d cycles, expected 925", cycles);
            cyc_fails = cyc_fails + 1;
        end
`ifndef NETLIST_SIM
        for (i=0;i<256;i=i+1) begin
            if (dut.ram[i]!==vexp[i]) begin
                if (fwd_fails<8) $display("FWD_MISMATCH [%0d] got %0h exp %0h", i, dut.ram[i], vexp[i]);
                fwd_fails=fwd_fails+1;
            end
        end
        if (fwd_fails==0 && cyc_fails==0) $display("TB_NTT_TOP PASS: 256/256 fwd match, cycles=%0d", cycles);
        else $display("TB_NTT_TOP FAILS=%0d/256 fwd, cycle_errors=%0d", fwd_fails, cyc_fails);
`endif

        // ---------- output readout through port (both sims; board path) ----------
        // behavioral: ram holds the forward output; netlist: only this port is readable
        for (k=0;k<256;k=k+1) begin
            rd_addr <= k; #RD_DLY;
            if (rd_data!==vexp[k]) begin
                if (rdfails<8) $display("RD_MISMATCH [%0d] port %0h exp %0h", k, rd_data, vexp[k]);
                rdfails=rdfails+1;
            end
        end
        if (rdfails==0) $display("TB_RD_PORT PASS: 256/256 via rd_data");
        else $display("TB_RD_PORT FAILS=%0d/256", rdfails);
`ifdef NETLIST_SIM
        if (rdfails==0 && cyc_fails==0) $display("TB_NTT_TOP NETLIST PASS: 256/256 via port, cycles=%0d", cycles);
        else $display("TB_NTT_TOP NETLIST FAILS=%0d/256 cycle_errors=%0d", rdfails, cyc_fails);
`endif
        // ---------- inverse NTT roundtrip (behavioral only) ----------
`ifndef NETLIST_SIM
        for (i=0;i<256;i=i+1) begin
            @(posedge clk);
            wr_en <= 1; wr_addr <= i[7:0]; wr_data <= vexp[i];
        end
        @(posedge clk); wr_en <= 0;
        run_ntt(0);
        $display("INTT inv done, cycles=%0d", cycles);
        if (cycles !== 1186) begin
            $display("TB_NTT_TOP CYCLES FAIL: INTT took %0d cycles, expected 1186", cycles);
            cyc_fails = cyc_fails + 1;
        end
        for (i=0;i<256;i=i+1) begin
            if (dut.ram[i]!==vin[i]) begin
                if (inv_fails<8) $display("INV_MISMATCH [%0d] got %0h exp %0h", i, dut.ram[i], vin[i]);
                inv_fails=inv_fails+1;
            end
        end
        if (inv_fails==0 && cyc_fails==0) $display("TB_INVTT_TOP PASS: 256/256 inv roundtrip match");
        else $display("TB_INVTT_TOP FAILS=%0d/256 inv, cycle_errors=%0d", inv_fails, cyc_fails);
`endif
        $finish;
    end
    initial begin #2000000; $display("TIMEOUT"); $finish; end
endmodule
