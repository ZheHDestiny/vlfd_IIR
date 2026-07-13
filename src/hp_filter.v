`timescale 1ns/1ps

module top (
    input  wire clk,
    input  wire rst,
    input  wire sample_en,
    input  wire [15:0] audio_in,
    output wire [15:0] audio_out
);

    wire signed [15:0] in_s  = $signed(audio_in);
    wire signed [15:0] out_s;

    filter u_filter (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .x_in(in_s),
        .y_out(out_s)
    );

    assign audio_out = out_s;

endmodule


module filter (
    input  wire clk,
    input  wire rst,
    input  wire sample_en,
    input  wire signed [15:0] x_in,
    output wire signed [15:0] y_out
);

    localparam signed [17:0] B0_sec1 = 18'sd65499;
    localparam signed [17:0] A1_sec1 = -18'sd111616;
    localparam signed [17:0] A2_sec1 = 18'sd47732;

    localparam signed [17:0] B0_sec2 = 18'sd52429;
    localparam signed [17:0] A1_sec2 = -18'sd121265;
    localparam signed [17:0] A2_sec2 = 18'sd57524;

    wire signed [15:0] sec1_out;
    wire signed [15:0] sec2_out;

    biquad_highpass_opt #(
        .B0(B0_sec1), .A1(A1_sec1), .A2(A2_sec1)
    ) u_sec1 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .x_in(x_in),
        .y_out(sec1_out)
    );

    biquad_highpass_opt #(
        .B0(B0_sec2), .A1(A1_sec2), .A2(A2_sec2)
    ) u_sec2 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .x_in(sec1_out),
        .y_out(sec2_out)
    );

    assign y_out = sec2_out;

endmodule


module biquad_highpass_opt #(
    parameter signed [17:0] B0 = 18'sd0,
    parameter signed [17:0] A1 = 18'sd0,
    parameter signed [17:0] A2 = 18'sd0
) (
    input  wire clk,
    input  wire rst,
    input  wire sample_en,
    input  wire signed [15:0] x_in,
    output reg  signed [15:0] y_out
);

    reg signed [15:0] x1, x2;
    reg signed [15:0] y1, y2;

    reg sample_en_d1, sample_en_d2, sample_en_d3;
    reg signed [15:0] err_reg;

    wire sample_en_rise = sample_en_d2 & ~sample_en_d3;
    wire signed [18:0] x_diff = $signed(x_in) - ($signed(x1) <<< 1) + $signed(x2);
    wire signed [36:0] m_b0_fold = B0 * x_diff;
    wire signed [33:0] m_a1 = A1 * y1;
    wire signed [33:0] m_a2 = A2 * y2;

    wire signed [37:0] ext_m_b0 = {{1{m_b0_fold[36]}}, m_b0_fold};
    wire signed [37:0] ext_m_a1 = {{4{m_a1[33]}}, m_a1};
    wire signed [37:0] ext_m_a2 = {{4{m_a2[33]}}, m_a2};

    wire signed [37:0] acc = ext_m_b0 - ext_m_a1 - ext_m_a2;
    wire signed [37:0] acc_ef = acc + {{22{err_reg[15]}}, err_reg};
    wire signed [37:0] y_wide = acc_ef >>> 16;
    
    // 饱和截位保护
    wire signed [15:0] y_sat =
        (y_wide > 38'sd32767)  ? 16'sd32767 :
        (y_wide < -38'sd32768) ? -16'sd32768 :
                                 y_wide[15:0];

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            x1 <= 16'sd0;
            x2 <= 16'sd0;
            y1 <= 16'sd0;
            y2 <= 16'sd0;
            err_reg <= 16'sd0;
            y_out <= 16'sd0;
            sample_en_d1 <= 1'b0;
            sample_en_d2 <= 1'b0;
            sample_en_d3 <= 1'b0;
        end else begin
            sample_en_d1 <= sample_en;
            sample_en_d2 <= sample_en_d1;
            sample_en_d3 <= sample_en_d2;

            if (sample_en_rise) begin
                x2 <= x1;
                x1 <= x_in;
                y2 <= y1;
                y1 <= y_sat;
                y_out <= y_sat;
                err_reg <= acc_ef[15:0];
            end
        end
    end

endmodule