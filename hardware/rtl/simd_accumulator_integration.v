
`timescale 1ns/1ps

module simd_accumulator_integration (

    input wire clk,
    input wire rst,

    // Accumulator write interface
    input wire wr_en,
    input wire wr_bank,
    input wire [3:0] wr_addr,
    input wire signed [31:0] wr_data,

    // Processing request
    input wire start,
    input wire rd_bank,
    input wire [3:0] base_addr,

    // SIMD configuration
    input wire [127:0] bias_in,
    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,
    input wire [3:0] relu_enable,

    // Status
    output reg busy,
    output reg result_valid,
    output reg request_error,
    output reg write_blocked,

    // Result
    output wire [31:0] output_data

);

    localparam IDLE    = 2'd0;
    localparam ISSUE   = 2'd1;
    localparam CAPTURE = 2'd2;
    localparam OUTPUT  = 2'd3;

    reg [1:0] state;
    reg [1:0] lane_count;

    reg selected_bank;
    reg [3:0] selected_base;

    reg [127:0] accumulator_pack;

    reg [127:0] bias_reg;
    reg [127:0] multiplier_reg;
    reg [23:0] shift_reg;
    reg [3:0] relu_reg;

    wire signed [31:0] rd_data;
    wire rd_valid;

    reg rd_en;
    reg [3:0] rd_addr;

    wire memory_wr_en;

    // ----------------------------------------
    // Write protection
    // ----------------------------------------

    assign memory_wr_en =
        wr_en &&
        !(busy && wr_bank == selected_bank);

    // ----------------------------------------
    // Accumulator memory
    // ----------------------------------------

    accumulator_buffer accumulator_memory (

        .clk(clk),
        .rst(rst),

        .wr_en(memory_wr_en),
        .wr_bank(wr_bank),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .rd_en(rd_en),
        .rd_bank(selected_bank),
        .rd_addr(rd_addr),

        .rd_data(rd_data),
        .rd_valid(rd_valid)

    );

    // ----------------------------------------
    // SIMD processor
    // ----------------------------------------

    simd_postprocess simd_unit (

        .accumulator_in(accumulator_pack),
        .bias_in(bias_reg),
        .multiplier_in(multiplier_reg),
        .shift_in(shift_reg),
        .relu_enable(relu_reg),

        .output_data(output_data)

    );

    // ----------------------------------------
    // Read control
    // ----------------------------------------

    always @(*) begin

        rd_en = 1'b0;
        rd_addr = selected_base + lane_count;

        if (state == ISSUE)
            rd_en = 1'b1;

    end

    // ----------------------------------------
    // Controller
    // ----------------------------------------

    always @(posedge clk) begin

        if (rst) begin

            state <= IDLE;
            lane_count <= 0;

            selected_bank <= 0;
            selected_base <= 0;

            accumulator_pack <= 0;

            bias_reg <= 0;
            multiplier_reg <= 0;
            shift_reg <= 0;
            relu_reg <= 0;

            busy <= 0;
            result_valid <= 0;
            request_error <= 0;
            write_blocked <= 0;

        end else begin

            result_valid <= 0;
            request_error <= 0;
            write_blocked <= 0;

            // Report writes blocked during processing.
            if (wr_en && busy &&
                wr_bank == selected_bank)
                write_blocked <= 1;

            // Reject a request while busy.
            if (start && state != IDLE)
                request_error <= 1;

            case (state)

                IDLE: begin

                    busy <= 0;

                    if (start) begin

                        // Four consecutive addresses must fit.
                        if (base_addr > 4'd12) begin

                            request_error <= 1;

                        end else begin

                            selected_bank <= rd_bank;
                            selected_base <= base_addr;

                            bias_reg <= bias_in;
                            multiplier_reg <= multiplier_in;
                            shift_reg <= shift_in;
                            relu_reg <= relu_enable;

                            accumulator_pack <= 0;

                            lane_count <= 0;

                            busy <= 1;
                            state <= ISSUE;

                        end

                    end

                end

                ISSUE: begin

                    state <= CAPTURE;

                end

                CAPTURE: begin

                    if (rd_valid) begin

                        accumulator_pack[
                            lane_count*32 +: 32
                        ] <= rd_data;

                        if (lane_count == 3) begin

                            state <= OUTPUT;

                        end else begin

                            lane_count <= lane_count + 1'b1;
                            state <= ISSUE;

                        end

                    end

                end

                OUTPUT: begin

                    result_valid <= 1;
                    busy <= 0;

                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;
                    busy <= 0;

                end

            endcase

        end

    end

endmodule
