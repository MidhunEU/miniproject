// tb_fqmul.v - self-checking. Wave: clk, a, b, r (r valid 2 cycles after a,b).
// Expected values are (a*b)%3329, including 0 and the 3328 corner.
`timescale 1ns/1ps
module tb_fqmul;
    reg clk=0, rst=1;
    always #5 clk=~clk;
    reg [11:0] a,b;
    wire [11:0] r_dsp, r_lut;
    fqmul #(.USE_DSP(1)) dut_dsp (.clk(clk),.rst(rst),.a(a),.b(b),.r(r_dsp));
    fqmul #(.USE_DSP(0)) dut_lut (.clk(clk),.rst(rst),.a(a),.b(b),.r(r_lut));
    integer fails=0;
    task check(input [11:0] ta,input [11:0] tb_,input [11:0] exp);
        begin
            a=ta; b=tb_; @(posedge clk); @(posedge clk); @(posedge clk); #1;
            if (r_dsp!==exp) begin $display("FAIL DSP %0d*%0d=%0d exp %0d",ta,tb_,r_dsp,exp); fails=fails+1; end
            if (r_lut!==exp) begin $display("FAIL LUT %0d*%0d=%0d exp %0d",ta,tb_,r_lut,exp); fails=fails+1; end
            if (r_dsp!==r_lut) begin $display("FAIL DSP!=LUT"); fails=fails+1; end
        end
    endtask
    initial begin
        repeat(3) @(posedge clk); rst=0; @(posedge clk);
        check(0,0,0); check(1,1,1); check(3328,3328,1);
        check(100,200,(100*200)%3329); check(1234,2345,(1234*2345)%3329);
        check(3328,2,(3328*2)%3329); check(17,1729,(17*1729)%3329);
        if (fails==0) $display("TB_FQMUL PASS: DSP==LUT on all vectors");
        else $display("TB_FQMUL FAILS=%0d",fails);
        $finish;
    end
endmodule
