`timescale 1ns/1ps
// tb_ntt_all_vectors.v - full 256-pt forward NTT + INTT roundtrip across all 6 golden model vector sets.
// Tests: random, all_max, impulse_0, impulse_128, ramp, sparse_alt.
// Flow: copy all .hex from model/vectors/ into the simulation run directory.
module tb_ntt_all_vectors;
    reg clk = 0, rst = 1;
    always #10 clk = ~clk;   // 20 ns period = 50 MHz

    reg start = 0, mode_ct = 1;
    wire done, trig;
    wire [31:0] cycles;
    reg [7:0] rd_addr = 0;
    wire [11:0] rd_data;
    reg wr_en = 0;
    reg [7:0] wr_addr = 0;
    reg [11:0] wr_data = 0;

    ntt_top dut (
        .clk(clk), .rst(rst), .start(start), .mode_ct(mode_ct),
        .done(done), .trig(trig), .cycles(cycles),
        .wr_en(wr_en), .wr_addr(wr_addr), .wr_data(wr_data),
        .rd_addr(rd_addr), .rd_data(rd_data)
    );

    reg [11:0] vin  [0:255];
    reg [11:0] vexp [0:255];
    integer i, k, total_cases = 0, cases_passed = 0;
    integer fwd_fails, inv_fails, rdfails;

    task run_ntt(input mode);
        begin
            mode_ct = mode;
            @(posedge clk); start <= 1; @(posedge clk); start <= 0;
            wait(done == 1); @(posedge clk);
        end
    endtask

    task test_case(input [8*32:1] in_file, input [8*32:1] exp_file, input [8*16:1] cname);
        integer cur_fwd_fails, cur_inv_fails, cur_rdfails, cur_cyc_fails;
        begin
            total_cases = total_cases + 1;
            cur_fwd_fails = 0;
            cur_inv_fails = 0;
            cur_rdfails = 0;
            cur_cyc_fails = 0;

            $readmemh(in_file, vin);
            $readmemh(exp_file, vexp);

            // Dynamic load via runtime wr_en port
            for (i = 0; i < 256; i = i + 1) begin
                @(posedge clk);
                wr_en <= 1; wr_addr <= i[7:0]; wr_data <= vin[i];
            end
            @(posedge clk); wr_en <= 0;

            // 1. Forward NTT
            run_ntt(1);
            // Published numbers: 925 forward, 1186 for the INTT round trip.
            if (cycles !== 925) cur_cyc_fails = cur_cyc_fails + 1;
            for (i = 0; i < 256; i = i + 1) begin
                if (dut.ram[i] !== vexp[i]) cur_fwd_fails = cur_fwd_fails + 1;
            end

            // 2. Readout Port check
            for (k = 0; k < 256; k = k + 1) begin
                rd_addr <= k; #1;
                if (rd_data !== vexp[k]) cur_rdfails = cur_rdfails + 1;
            end

            // 3. Inverse NTT roundtrip (load via runtime wr_en port)
            for (i = 0; i < 256; i = i + 1) begin
                @(posedge clk);
                wr_en <= 1; wr_addr <= i[7:0]; wr_data <= vexp[i];
            end
            @(posedge clk); wr_en <= 0;
            run_ntt(0);
            if (cycles !== 1186) cur_cyc_fails = cur_cyc_fails + 1;
            for (i = 0; i < 256; i = i + 1) begin
                if (dut.ram[i] !== vin[i]) cur_inv_fails = cur_inv_fails + 1;
            end

            if (cur_fwd_fails == 0 && cur_rdfails == 0 && cur_inv_fails == 0 && cur_cyc_fails == 0) begin
                $display("CASE PASS [%0s]: 256/256 fwd, port, inv roundtrip match (cycles=%0d)", cname, cycles);
                cases_passed = cases_passed + 1;
            end else begin
                $display("CASE FAIL [%0s]: fwd_fails=%0d rdfails=%0d inv_fails=%0d cycle_errors=%0d", cname, cur_fwd_fails, cur_rdfails, cur_inv_fails, cur_cyc_fails);
            end
        end
    endtask

    initial begin
        repeat(4) @(posedge clk);
        rst = 0;
        @(posedge clk);

        test_case("ntt_random_in.hex",      "ntt_random_exp.hex",      "random");
        test_case("ntt_all_max_in.hex",     "ntt_all_max_exp.hex",     "all_max");
        test_case("ntt_impulse_0_in.hex",   "ntt_impulse_0_exp.hex",   "impulse_0");
        test_case("ntt_impulse_128_in.hex", "ntt_impulse_128_exp.hex", "impulse_128");
        test_case("ntt_ramp_in.hex",        "ntt_ramp_exp.hex",        "ramp");
        test_case("ntt_sparse_alt_in.hex",  "ntt_sparse_alt_exp.hex",  "sparse_alt");

        if (cases_passed == total_cases)
            $display("TB_ALL_VECTORS PASS: %0d/%0d cases matched fwd + inv roundtrip", cases_passed, total_cases);
        else
            $display("TB_ALL_VECTORS FAIL: %0d/%0d passed", cases_passed, total_cases);

        $finish;
    end

    initial begin #12000000; $display("TIMEOUT"); $finish; end
endmodule
