`timescale 1ns/1ps

module systolic_array_accum (
    input wire clk,
    input wire rst,

    input wire weight_load,
    input wire weight_commit,
    input wire [127:0] weights_in,

    input wire [31:0] activation_in,
    input wire [127:0] psum_seed,
    input wire input_valid,

    output wire [127:0] outputs,
    output wire output_valid,

    output wire [127:0] weights_active_debug,
    output wire [127:0] weights_shadow_debug
);

    wire signed [7:0] activation_by_row [0:3];

    wire signed [31:0] psum [0:3][0:3];
    wire valid [0:3][0:3];

    // Activation skew registers
    reg signed [7:0] act1_d1;

    reg signed [7:0] act2_d1;
    reg signed [7:0] act2_d2;

    reg signed [7:0] act3_d1;
    reg signed [7:0] act3_d2;
    reg signed [7:0] act3_d3;

    always @(posedge clk) begin
        if (rst) begin
            act1_d1 <= 0;

            act2_d1 <= 0;
            act2_d2 <= 0;

            act3_d1 <= 0;
            act3_d2 <= 0;
            act3_d3 <= 0;
        end
        else begin
            act1_d1 <= activation_in[15:8];

            act2_d1 <= activation_in[23:16];
            act2_d2 <= act2_d1;

            act3_d1 <= activation_in[31:24];
            act3_d2 <= act3_d1;
            act3_d3 <= act3_d2;
        end
    end

    assign activation_by_row[0] = activation_in[7:0];
    assign activation_by_row[1] = act1_d1;
    assign activation_by_row[2] = act2_d2;
    assign activation_by_row[3] = act3_d3;

    genvar r, c;

    generate
        for (r = 0; r < 4; r = r + 1) begin : ROW
            for (c = 0; c < 4; c = c + 1) begin : COL

                if (r == 0) begin : FIRST_ROW

                    systolic_pe pe (
                        .clk(clk),
                        .rst(rst),

                        .weight_load(weight_load),
                        .weight_commit(weight_commit),
                        .weight_in(weights_in[(r*4+c)*8 +: 8]),

                        .activation_in(activation_by_row[r]),

                        // New feature: initial partial sum
                        .psum_in(psum_seed[c*32 +: 32]),

                        .valid_in(input_valid),

                        .psum_out(psum[r][c]),
                        .valid_out(valid[r][c]),

                        .weight_active(
                            weights_active_debug[(r*4+c)*8 +: 8]
                        ),

                        .weight_shadow(
                            weights_shadow_debug[(r*4+c)*8 +: 8]
                        )
                    );

                end
                else begin : OTHER_ROWS

                    systolic_pe pe (
                        .clk(clk),
                        .rst(rst),

                        .weight_load(weight_load),
                        .weight_commit(weight_commit),
                        .weight_in(weights_in[(r*4+c)*8 +: 8]),

                        .activation_in(activation_by_row[r]),

                        .psum_in(psum[r-1][c]),
                        .valid_in(valid[r-1][c]),

                        .psum_out(psum[r][c]),
                        .valid_out(valid[r][c]),

                        .weight_active(
                            weights_active_debug[(r*4+c)*8 +: 8]
                        ),

                        .weight_shadow(
                            weights_shadow_debug[(r*4+c)*8 +: 8]
                        )
                    );

                end
            end
        end
    endgenerate

    assign outputs[31:0]   = psum[3][0];
    assign outputs[63:32]  = psum[3][1];
    assign outputs[95:64]  = psum[3][2];
    assign outputs[127:96] = psum[3][3];

    assign output_valid = valid[3][0];

endmodule