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

    localparam signed [17:0] B0_sec1 = 18'sd14013;
    localparam signed [17:0] A1_sec1 = -18'sd114407;
    localparam signed [17:0] A2_sec1 = 18'sd50849;

    biquad_highpass_opt #(
        .B0(B0_sec1), 
        .A1(A1_sec1), 
        .A2(A2_sec1)
    ) u_sec1 (
        .clk(clk),
        .rst(rst),
        .sample_en(sample_en),
        .x_in(x_in),
        .y_out(y_out)
    );

endmodule



// 特性：48-bit Q23.24 + 内部反馈四舍五入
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
    reg signed [47:0] y1, y2;

    reg sample_en_d1, sample_en_d2, sample_en_d3;
    wire sample_en_rise = sample_en_d2 & ~sample_en_d3;

    localparam signed [71:0] Y_MAX = 72'sd140737488355327;
    localparam signed [71:0] Y_MIN = -72'sd140737488355328;

    wire signed [18:0] x_diff = $signed(x_in) - ($signed(x1) <<< 1) + $signed(x2);
    wire signed [36:0] m_b0_fold = B0 * x_diff;

    wire signed [65:0] m_a1 = A1 * y1;
    wire signed [65:0] m_a2 = A2 * y2;

    wire signed [71:0] ext_m_b0 = $signed(m_b0_fold) <<< 24;
    wire signed [71:0] ext_m_a1 = $signed(m_a1);
    wire signed [71:0] ext_m_a2 = $signed(m_a2);

    wire signed [71:0] acc = ext_m_b0 - ext_m_a1 - ext_m_a2;

    wire signed [71:0] acc_rnd_internal = acc + 72'sd32768;
    wire signed [71:0] y_wide = acc_rnd_internal >>> 16;
    
    wire signed [47:0] y_next =
        (y_wide > Y_MAX) ? Y_MAX[47:0] :
        (y_wide < Y_MIN) ? Y_MIN[47:0] :
                           y_wide[47:0];

    wire signed [47:0] y_rnd = y_next + 48'sd8388608;

    wire signed [23:0] y_int = $signed(y_rnd[47:24]);
    
    wire signed [15:0] y_sat =
        (y_int > 24'sd32767)  ? 16'sd32767 :
        (y_int < -24'sd32768) ? -16'sd32768 :
                                y_int[15:0];

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            x1 <= 16'sd0;
            x2 <= 16'sd0;
            y1 <= 48'sd0;
            y2 <= 48'sd0;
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
                y1 <= y_next;
                
                y_out <= y_sat;
            end
        end
    end

endmodule