// tb_butterfly.v - CT + GS vs model.py ct()/gs(). Wave: mode_ct, a,b,z -> (2 clk) a2,b2,valid_out.
`timescale 1ns/1ps
module tb_butterfly;
    reg clk=0, rst=1;
    always #5 clk=~clk;
    reg valid_in, mode_ct;
    reg [11:0] a,b,z;
    wire [11:0] a2,b2;
    wire valid_out;
    butterfly dut (.clk(clk),.rst(rst),.valid_in(valid_in),.mode_ct(mode_ct),.a(a),.b(b),.z(z),.a2(a2),.b2(b2),.valid_out(valid_out));
    integer fails=0;
    task run_ct(input [11:0] ta,input [11:0] tb_,input [11:0] tz);
        reg [11:0] ea, eb;
        begin
            ea=(ta+tb_*tz)%3329; eb=(ta+3329-tb_*tz%3329)%3329;
            mode_ct=1; a=ta; b=tb_; z=tz; valid_in=1; @(posedge clk); valid_in=0;
            @(posedge clk); @(posedge clk); #1;
            if (a2!==ea||b2!==eb) begin $display("FAIL CT a=%0d b=%0d z=%0d got %0d,%0d exp %0d,%0d",ta,tb_,tz,a2,b2,ea,eb); fails=fails+1; end
            @(posedge clk);
        end
    endtask
    task run_gs(input [11:0] ta,input [11:0] tb_,input [11:0] tz);
        reg [11:0] ea, eb;
        begin
            ea=(ta+tb_)%3329; eb=((tb_+3329-ta)*tz)%3329; // ref: b2=(b-a)*z
            mode_ct=0; a=ta; b=tb_; z=tz; valid_in=1; @(posedge clk); valid_in=0;
            @(posedge clk); @(posedge clk); #1;
            if (a2!==ea||b2!==eb) begin $display("FAIL GS a=%0d b=%0d z=%0d got %0d,%0d exp %0d,%0d",ta,tb_,tz,a2,b2,ea,eb); fails=fails+1; end
            @(posedge clk);
        end
    endtask
    initial begin
        valid_in=0; mode_ct=1; a=0;b=0;z=0;
        repeat(3) @(posedge clk); rst=0; @(posedge clk);
        run_ct(100,200,1729); run_ct(3328,3328,1); run_ct(0,5,2580); run_ct(1234,2345,17);
        run_ct(3328,3328,2); run_ct(3000,3000,3328);   // a+b > 4096 (12-bit wrap corner)
        run_gs(100,200,1729); run_gs(3328,1,2580); run_gs(0,0,1); run_gs(3000,100,55);
        run_gs(3000,3000,1); run_gs(3328,3328,3328);  // a+b > 4096 + max product corner
        if (fails==0) $display("TB_BUTTERFLY PASS: CT+GS match model.py");
        else $display("TB_BUTTERFLY FAILS=%0d",fails);
        $finish;
    end
endmodule
