// ntt_top.v - single-butterfly iterative NTT/INTT engine with multiplier sharing.
// PL-only, Zynq-7000. In-place 256x12 RAM + 128x12 zeta ROM.
// Memory write: runtime loading via wr_en/wr_addr/wr_data is honoured only while
// the engine is idle (st==S_IDLE); writes asserted during a transform are ignored
// rather than landing in the middle of a layer. Synthesis RAM_INIT preloads instead.
// Output readout: checked out through rd_addr/rd_data.
// MODE: mode_ct=1 forward NTT (CT), 0 inverse (GS layers + shared-butterfly xINV128 scale pass).
// mode_ct is sampled at START and latched into mode_r for the whole run, so it may
// change while trig=1 without corrupting the layer schedule.
// TRIG=1 while busy. cycles = clocks START->DONE. DONE pulses 1 cycle.
module ntt_top #(parameter Q = 3329,
                 parameter USE_DSP = 1)           // MULT knob: 1=DSP48, 0=LUT (set via synth -generic)
(
    input  wire        clk, rst, start, mode_ct,
    output reg         done, trig,
    output reg  [31:0] cycles,
    // runtime write port: allows loading coefficients dynamically without resynthesis
    input  wire        wr_en,
    input  wire [7:0]  wr_addr,
    input  wire [11:0] wr_data,
    // readout: keeps RAM/datapath from trim + board verification path
    input  wire [7:0]  rd_addr,
    output wire [11:0] rd_data
);
    // MEM knob: see ROM below. Coeff `ram` is 2R+2W multi-port, unmappable to
    // BRAM/LUTRAM on 7-series (Synth 8-4767 -> registers in ALL variants).
    // Single `ram` name kept so testbenches (dut.ram[i]) work for all variants.
    reg [11:0] ram [0:255];
`ifdef RAM_INIT
    // TEST/BOARD PRELOAD: preload coeff RAM if hex file provided
    initial $readmemh("ram_init.hex", ram);
`endif
    assign rd_data = ram[rd_addr];

    // ROM knob via synth -verilog_define ROM_BRAM (V1,V2) or not (V3,V4).
    // The ROM is never written, so without ROM_BRAM Vivado constant-folds it
    // into LUT logic instead of LUTRAM: util.rpt reports LUT as Memory = 0 and
    // RAMB18 = 0 for V3/V4. The ram_style hint below is not honored for a
    // read-only array; the reports are the evidence, not the attribute.
`ifdef ROM_BRAM
    (* ram_style = "block" *) reg [11:0] rom [0:127];
`else
    (* ram_style = "distributed" *) reg [11:0] rom [0:127];
`endif
    initial $readmemh("zeta_rom.hex", rom);

    // --- single shared butterfly (2-cycle) for both transform layers and INTT scaling ---
    reg         bf_valid, bf_mode;
    reg  [11:0] bf_a, bf_b, bf_z;
    reg  [7:0]  bf_wa0, bf_wa1;
    reg         sc_mode;
    wire [11:0] bf_a2, bf_b2;
    wire        bf_vld;
    butterfly #(.Q(Q), .USE_DSP(USE_DSP)) u_bf (
        .clk(clk), .rst(rst), .valid_in(bf_valid), .mode_ct(bf_mode),
        .a(bf_a), .b(bf_b), .z(bf_z), .a2(bf_a2), .b2(bf_b2), .valid_out(bf_vld)
    );

    // --- delayed writeback for butterfly: the write enable is bf_vld (the
    // butterfly's own valid_out), but the addresses and the scale-mode flag still
    // ride two fixed registers below, and the FSM drain is a fixed flush_cnt==3.
    // If the butterfly gains a stage, bf_vld moves and these do not: keep them in
    // step (the latency is 2 cycles, as butterfly.v's v_d1/v_d2 assume).
    reg [7:0] wa0_1, wa0_2, wa1_1, wa1_2;
    reg sc_m1, sc_m2;

    // --- FSM ---
    localparam S_IDLE=0, S_LAYER=1, S_FLUSH=2, S_SCALE=3, S_SFLUSH=4, S_DONE=5;
    reg [2:0] st;
    reg [7:0] len;          // 128..2 (fwd) or 2..128 (inv)
    reg [7:0] blk;          // block start
    reg [7:0] t;            // offset inside block 0..len-1
    reg [7:0] zeta_ptr;     // fwd: 1..127 ascending ; inv: 127..0 descending
    reg [8:0] sc_idx;       // 0..256
    reg [2:0] flush_cnt;
    reg mode_r;             // mode_ct latched at START; used everywhere after that

    always @(posedge clk) begin
        if (rst) begin
            st<=S_IDLE; done<=0; trig<=0; cycles<=0;
            bf_valid<=0; bf_mode<=1; bf_a<=0; bf_b<=0; bf_z<=0; bf_wa0<=0; bf_wa1<=0; sc_mode<=0;
            len<=128; blk<=0; t<=0; zeta_ptr<=0; mode_r<=1;
            wa0_1<=0; wa0_2<=0; wa1_1<=0; wa1_2<=0;
            sc_m1<=0; sc_m2<=0;
            sc_idx<=0; flush_cnt<=0;
        end else begin
            if (trig) cycles <= cycles + 1;

            // address/mode shift beside the butterfly pipeline
            wa0_1<=bf_wa0; wa0_2<=wa0_1;
            wa1_1<=bf_wa1; wa1_2<=wa1_1;
            sc_m1<=sc_mode; sc_m2<=sc_m1;

            // RAM writeback: butterfly writes take priority. The external write
            // port is only honoured while idle - a write during a transform would
            // otherwise land in RAM between layers and corrupt live coefficients.
            if (bf_vld) begin
                if (!sc_m2) ram[wa0_2] <= bf_a2;
                ram[wa1_2] <= bf_b2;
            end else if (wr_en && st == S_IDLE) begin
                ram[wr_addr] <= wr_data;
            end

            case (st)
            S_IDLE: begin
                done<=0; bf_valid<=0; sc_mode<=0;
                if (start) begin
                    trig<=1; cycles<=0; done<=0;
                    mode_r<=mode_ct;        // latch: the run owns this value
                    bf_mode<=mode_ct;
                    if (mode_ct) begin len<=128; zeta_ptr<=1; end
                    else begin len<=2; zeta_ptr<=127; end
                    blk<=0; t<=0; bf_valid<=0; st<=S_LAYER;
                end
            end
            S_LAYER: begin
                bf_valid<=1;
                sc_mode<=0;
                bf_a<=ram[blk+t]; bf_b<=ram[blk+t+len]; bf_z<=rom[zeta_ptr];
                bf_wa0<=blk+t; bf_wa1<=blk+t+len;
                if (t+1 == len) begin
                    t<=0;
                    if (blk + (len<<1) >= 256) begin
                        st<=S_FLUSH; flush_cnt<=0;
                        zeta_ptr <= mode_r ? (zeta_ptr+1) : (zeta_ptr-1); // step past last-used zeta
                    end else begin
                        blk<=blk+(len<<1);
                        zeta_ptr <= mode_r ? (zeta_ptr+1) : (zeta_ptr-1);
                    end
                end else t<=t+1;
            end
            S_FLUSH: begin
                bf_valid<=0;
                sc_mode<=0;
                flush_cnt<=flush_cnt+1;
                if (flush_cnt==3) begin // 2 (bf) + 1 (RAM write settle) drained
                    if (mode_r ? (len>2) : (len<128)) begin
                        len <= mode_r ? (len>>1) : (len<<1);
                        blk<=0; t<=0; st<=S_LAYER;
                    end else if (!mode_r) begin
                        sc_idx<=0; st<=S_SCALE;
                    end else st<=S_DONE;
                end
            end
            S_SCALE: begin // INTT only: reuse butterfly in GS mode with a=0, b=ram[sc_idx], z=3303 -> b2=(b-a)*z mod q
                if (sc_idx < 256) begin
                    bf_valid<=1;
                    sc_mode<=1;
                    bf_mode<=0;             // GS mode
                    bf_a<=12'd0;
                    bf_b<=ram[sc_idx[7:0]];
                    bf_z<=12'd3303;         // 128^-1 mod 3329
                    bf_wa0<=8'd0;
                    bf_wa1<=sc_idx[7:0];
                    sc_idx<=sc_idx+1;
                end else begin
                    bf_valid<=0;
                    sc_mode<=0;
                    st<=S_SFLUSH;
                    flush_cnt<=0;
                end
            end
            S_SFLUSH: begin
                flush_cnt<=flush_cnt+1;
                if (flush_cnt==3) st<=S_DONE;
            end
            S_DONE: begin bf_valid<=0; sc_mode<=0; trig<=0; done<=1; st<=S_IDLE; end
            default: begin          // st is 3 bits for 6 states: never hang on an illegal one
                st<=S_IDLE; trig<=0; done<=0; bf_valid<=0; sc_mode<=0;
            end
            endcase
        end
    end
endmodule
