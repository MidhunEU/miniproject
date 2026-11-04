// tb_fqmul.v - self-checking. Wave: clk, a, b, r (r valid 2 cycles after a,b).
// Compares both MULT knobs (DSP and LUT) against (a*b)%3329 on directed
// corners, a boundary grid, and random pairs. The full 24-bit product space
// is checked separately in tb_barrett.v.
`timescale 1ns/1ps
module tb_fqmul;
    reg clk=0, rst=1;
    always #5 clk=~clk;
    reg [11:0] a,b;
    wire [11:0] r_dsp, r_lut;
    fqmul #(.USE_DSP(1)) dut_dsp (.clk(clk),.rst(rst),.a(a),.b(b),.r(r_dsp));
    fqmul #(.USE_DSP(0)) dut_lut (.clk(clk),.rst(rst),.a(a),.b(b),.r(r_lut));
    integer fails=0;
    integer i;
    reg [11:0] bvals [0:6];
    reg [11:0] ra, rb;
    function [11:0] rand_q;
        input integer dummy;
        integer v;
        begin
            v = $random & 32'h7fffffff;
            rand_q = v % 3329;
        end
    endfunction
    task check(input [11:0] ta,input [11:0] tb_,input [11:0] exp);
        begin
            a=ta; b=tb_; @(posedge clk); @(posedge clk); @(posedge clk); #1;
            if (r_dsp!==exp) begin $display("FAIL DSP %0d*%0d=%0d exp %0d",ta,tb_,r_dsp,exp); fails=fails+1; end
            if (r_lut!==exp) begin $display("FAIL LUT %0d*%0d=%0d exp %0d",ta,tb_,r_lut,exp); fails=fails+1; end
            if (r_dsp!==r_lut) begin $display("FAIL DSP!=LUT"); fails=fails+1; end
        end
    endtask
    initial begin
        bvals[0]=0; bvals[1]=1; bvals[2]=2; bvals[3]=3;
        bvals[4]=1664; bvals[5]=3327; bvals[6]=3328;
        repeat(3) @(posedge clk); rst=0; @(posedge clk);
        // directed corners
        check(0,0,0); check(1,1,1); check(3328,3328,1);
        check(100,200,(100*200)%3329); check(1234,2345,(1234*2345)%3329);
        check(3328,2,(3328*2)%3329); check(17,1729,(17*1729)%3329);
        // boundary grid: every a, seven b values (23,303 vectors)
        for (i=0; i<3329; i=i+1) begin
            check(i[11:0], bvals[0], (i*bvals[0])%3329);
            check(i[11:0], bvals[1], (i*bvals[1])%3329);
            check(i[11:0], bvals[2], (i*bvals[2])%3329);
            check(i[11:0], bvals[3], (i*bvals[3])%3329);
            check(i[11:0], bvals[4], (i*bvals[4])%3329);
            check(i[11:0], bvals[5], (i*bvals[5])%3329);
            check(i[11:0], bvals[6], (i*bvals[6])%3329);
        end
        // random pairs
        for (i=0; i<10000; i=i+1) begin
            ra = rand_q(0);
            rb = rand_q(0);
            check(ra, rb, (ra*rb)%3329);
        end
        if (fails==0) $display("TB_FQMUL PASS: DSP==LUT on all vectors (33310 checks)");
        else $display("TB_FQMUL FAILS=%0d",fails);
        $finish;
    end
endmodule
