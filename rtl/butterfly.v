// butterfly.v - mode-selected CT/GS, shares one fqmul. Latency 2 (matches fqmul).
// mode_ct=1: CT fwd  a'=(a+b*z) b'=(a-b*z)
// mode_ct=0: GS inv  a'=(a+b)   b'=((a-b)*z)
// valid_out = valid_in delayed 2 cycles. Check in Vivado wave: valid, a2, b2.
module butterfly #(parameter Q = 3329, parameter USE_DSP = 1) (
    input  wire        clk, rst,
    input  wire        valid_in,
    input  wire        mode_ct,
    input  wire [11:0] a, b, z,
    output wire [11:0] a2, b2,
    output wire        valid_out
);
    // 13-bit sum: 3328 + 3328 = 6656 does not fit in 12 bits. Keeping the width
    // explicit means this stays correct even if Q is narrowed later.
    wire [12:0] sum_full = a + b;
    wire [11:0] sum  = (sum_full >= Q) ? (sum_full - Q) : sum_full[11:0];
    wire [11:0] negdiff = (b >= a) ? (b - a) : (b + Q - a); // (b-a) mod q (GS per FIPS/ref: b2=(b-a)*z)
    wire [11:0] m_in = mode_ct ? b : negdiff;
    wire [11:0] m_out;
    fqmul #(.Q(Q), .USE_DSP(USE_DSP)) u_mul (
        .clk(clk), .rst(rst), .a(m_in), .b(z), .r(m_out)
    );
    reg [11:0] a_d1, a_d2, sum_d1, sum_d2;
    reg mode_d1, mode_d2, v_d1, v_d2;
    always @(posedge clk) begin
        if (rst) begin
            a_d1<=0; a_d2<=0; sum_d1<=0; sum_d2<=0;
            mode_d1<=0; mode_d2<=0; v_d1<=0; v_d2<=0;
        end else begin
            a_d1<=a; a_d2<=a_d1;
            sum_d1<=sum; sum_d2<=sum_d1;
            mode_d1<=mode_ct; mode_d2<=mode_d1;
            v_d1<=valid_in; v_d2<=v_d1;
        end
    end
    wire [12:0] ct_a_sum = a_d2 + m_out;
    wire [11:0] ct_a = (ct_a_sum >= Q) ? (ct_a_sum - Q) : ct_a_sum[11:0];
    wire [11:0] ct_b = (a_d2 >= m_out) ? (a_d2 - m_out) : (a_d2 + Q - m_out);
    assign a2 = mode_d2 ? ct_a : sum_d2;
    assign b2 = mode_d2 ? ct_b : m_out;
    assign valid_out = v_d2;
endmodule
