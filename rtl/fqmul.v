// fqmul.v - (a*b) mod 3329, 2-stage pipeline, 1/cycle throughput.
// USE_DSP=1 -> DSP48 mult; USE_DSP=0 -> LUT-inferred parallel mult (same function):
// the LUT variant is the same a*b with (* use_dsp = "no" *), not a shift-add chain.
// Shift-add logic lives in barrett.v, for its two constant multiplies.
// This is the MULT knob (V1..V4). Verify both give identical outputs in tb.
module fqmul #(parameter Q = 3329, parameter USE_DSP = 1) (
    input  wire        clk, rst,
    input  wire [11:0] a, b,
    output reg  [11:0] r
);
    // The two branches below are deliberately identical apart from the use_dsp
    // attribute; Verilog cannot put an attribute behind a generate condition, so
    // any functional change to the multiply/reduce must be made in both. The
    // equivalence is checked by tb/tb_fqmul.v, which elaborates one of each.
    generate
        if (USE_DSP == 1) begin : g_dsp
            (* use_dsp = "yes" *) reg [23:0] p1;
            always @(posedge clk) begin
                if (rst) p1 <= 24'd0;
                else p1 <= a * b;
            end
            wire [11:0] red;
            barrett #(.Q(Q)) u_red (.p(p1), .r(red));
            always @(posedge clk) begin
                if (rst) r <= 12'd0;
                else r <= red;
            end
        end else begin : g_lut
            (* use_dsp = "no" *) reg [23:0] p1;
            always @(posedge clk) begin
                if (rst) p1 <= 24'd0;
                else p1 <= a * b;
            end
            wire [11:0] red;
            barrett #(.Q(Q)) u_red (.p(p1), .r(red));
            always @(posedge clk) begin
                if (rst) r <= 12'd0;
                else r <= red;
            end
        end
    endgenerate
endmodule
