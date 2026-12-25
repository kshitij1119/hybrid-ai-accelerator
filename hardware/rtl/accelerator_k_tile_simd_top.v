`timescale 1ns/1ps

module accelerator_k_tile_simd_top (
    input wire clk,
    input wire rst,

    // Activation buffer host interface
    input wire act_wr_en,
    input wire act_wr_bank,
    input wire [1:0] act_wr_addr,
    input wire [31:0] act_wr_data,

    // Weight buffer host interface
    input wire weight_wr_en,
    input wire weight_wr_bank,
    input wire [1:0] weight_wr_addr,
    input wire [31:0] weight_wr_data,

    // Job configuration
    input wire start,
    input wire acc_bank,
    input wire [3:0] acc_base_addr,
    input wire [7:0] k_tiles_total,

    // Tile submission
    input wire tile_submit,
    input wire selected_act_bank,
    input wire [1:0] selected_act_addr,
    input wire selected_weight_bank,

    // SIMD configuration
    input wire [127:0] bias_in,
    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,
    input wire [3:0] relu_enable,

    // Status
    output wire tile_ready,
    output wire busy,
    output reg done,
    output reg result_valid,
    output wire error,

    // Results
    output reg [127:0] accumulator_results,
    output reg [31:0] simd_results
);

    // ------------------------------------------------
    // Internal control
    // ------------------------------------------------

    reg core_start;
    reg job_active;
    reg start_armed;
    reg error_sticky;

    reg [127:0] bias_latched;
    reg [127:0] multiplier_latched;
    reg [23:0] shift_latched;
    reg [3:0] relu_latched;

    wire core_busy;
    wire core_done;
    wire core_error;
    wire core_tile_ready;

    wire [127:0] core_results;
    wire [31:0] postprocess_results;

    wire core_start_allowed;

    assign core_start_allowed =
        !job_active && !core_busy;

    assign busy =
        job_active || core_busy || core_start;

    assign tile_ready =
        job_active && core_tile_ready;

    assign error =
        error_sticky || core_error;

    // ------------------------------------------------
    // Buffer write protection
    // ------------------------------------------------

    wire safe_act_wr_en;
    wire safe_weight_wr_en;

    assign safe_act_wr_en =
        act_wr_en && !busy;

    assign safe_weight_wr_en =
        weight_wr_en && !busy;

    // ------------------------------------------------
    // K-tile accelerator
    // ------------------------------------------------

    accelerator_k_tile_top accelerator (
        .clk(clk),
        .rst(rst),

        .act_wr_en(safe_act_wr_en),
        .act_wr_bank(act_wr_bank),
        .act_wr_addr(act_wr_addr),
        .act_wr_data(act_wr_data),

        .weight_wr_en(safe_weight_wr_en),
        .weight_wr_bank(weight_wr_bank),
        .weight_wr_addr(weight_wr_addr),
        .weight_wr_data(weight_wr_data),

        .start(core_start),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_submit(tile_submit && job_active),
        .selected_act_bank(selected_act_bank),
        .selected_act_addr(selected_act_addr),
        .selected_weight_bank(selected_weight_bank),

        .tile_ready(core_tile_ready),
        .busy(core_busy),
        .done(core_done),
        .error(core_error),
        .final_results(core_results)
    );

    // ------------------------------------------------
    // SIMD postprocessor
    // ------------------------------------------------

    simd_postprocess postprocessor (
        .accumulator_in(core_results),
        .bias_in(bias_latched),
        .multiplier_in(multiplier_latched),
        .shift_in(shift_latched),
        .relu_enable(relu_latched),
        .output_data(postprocess_results)
    );

    // ------------------------------------------------
    // Top-level control
    // ------------------------------------------------

    always @(posedge clk) begin

        if (rst) begin
            core_start <= 1'b0;
            job_active <= 1'b0;
            start_armed <= 1'b1;
            error_sticky <= 1'b0;

            bias_latched <= 128'd0;
            multiplier_latched <= 128'd0;
            shift_latched <= 24'd0;
            relu_latched <= 4'd0;

            accumulator_results <= 128'd0;
            simd_results <= 32'd0;

            done <= 1'b0;
            result_valid <= 1'b0;
        end

        else begin

            // Default pulse behaviour
            core_start <= 1'b0;
            done <= 1'b0;
            result_valid <= 1'b0;

            // Rearm only after start is released
            if (!start)
                start_armed <= 1'b1;

            // Detect attempted writes during a job
            if (job_active &&
                (act_wr_en || weight_wr_en))
                error_sticky <= 1'b1;

            // Accept each start assertion only once
            if (start && start_armed) begin

                start_armed <= 1'b0;

                if (!core_start_allowed) begin
                    error_sticky <= 1'b1;
                end

                else if ((k_tiles_total == 0) ||
                         (acc_base_addr > 12)) begin

                    error_sticky <= 1'b1;
                end

                else begin

                    // Latch job configuration
                    bias_latched <= bias_in;
                    multiplier_latched <= multiplier_in;
                    shift_latched <= shift_in;
                    relu_latched <= relu_enable;

                    accumulator_results <= 128'd0;
                    simd_results <= 32'd0;

                    error_sticky <= 1'b0;
                    job_active <= 1'b1;

                    // Start the underlying accelerator
                    core_start <= 1'b1;
                end
            end

            // Capture completed accelerator results
            if (core_done) begin

                accumulator_results <= core_results;
                simd_results <= postprocess_results;

                job_active <= 1'b0;

                done <= 1'b1;
                result_valid <= 1'b1;
            end

            // Preserve accelerator errors
            if (core_error)
                error_sticky <= 1'b1;

        end
    end

endmodule