`timescale 1ns/1ps

module accelerator_streaming_simd_top (
    input wire clk,
    input wire rst,

    input wire start,
    input wire acc_bank,
    input wire [3:0] acc_base_addr,
    input wire [7:0] k_tiles_total,

    input wire tile_valid,
    output wire tile_ready,
    input wire [127:0] tile_weights,
    input wire [31:0] tile_activation,

    input wire [127:0] bias_in,
    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,
    input wire [3:0] relu_enable,

    output wire busy,
    output reg done,
    output reg result_valid,
    output wire error,

    output reg [127:0] accumulator_results,
    output reg [31:0] simd_results
);

    reg core_start;
    reg job_active;
    reg start_armed;
    reg error_sticky;

    reg [127:0] bias_latched;
    reg [127:0] multiplier_latched;
    reg [23:0] shift_latched;
    reg [3:0] relu_latched;

    reg acc_bank_latched;
    reg [3:0] acc_base_latched;
    reg [7:0] k_tiles_latched;

    wire core_busy;
    wire core_done;
    wire core_error;

    wire [127:0] core_results;
    wire core_tile_ready;

    wire simd_out_valid;
    wire [31:0] pipeline_results;

    assign busy = job_active || core_busy || core_start;

    assign error = error_sticky || core_error;

    assign tile_ready =
        job_active && core_tile_ready;

    // --------------------------------------------------------
    // K-TILE ACCUMULATOR
    // --------------------------------------------------------

    k_tile_accumulator_controller core (
        .clk(clk),
        .rst(rst),

        .start(core_start),
        .bank(acc_bank_latched),
        .base_addr(acc_base_latched),
        .k_tiles_total(k_tiles_latched),

        .tile_valid(tile_valid && job_active),
        .tile_ready(core_tile_ready),

        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .busy(core_busy),
        .done(core_done),
        .error(core_error),

        .final_results(core_results)
    );

    // --------------------------------------------------------
    // FOUR-STAGE SIMD PIPELINE
    // --------------------------------------------------------

    simd_postprocess_pipeline postprocessor (
        .clk(clk),
        .rst(rst),

        .in_valid(core_done),

        .accumulator_in(core_results),
        .bias_in(bias_latched),
        .multiplier_in(multiplier_latched),
        .shift_in(shift_latched),
        .relu_enable(relu_latched),

        .out_valid(simd_out_valid),
        .output_data(pipeline_results)
    );

    // --------------------------------------------------------
    // TOP-LEVEL CONTROL
    // --------------------------------------------------------

    always @(posedge clk) begin

        if (rst) begin

            core_start <= 0;
            job_active <= 0;
            start_armed <= 1;
            error_sticky <= 0;

            acc_bank_latched <= 0;
            acc_base_latched <= 0;
            k_tiles_latched <= 0;

            bias_latched <= 0;
            multiplier_latched <= 0;
            shift_latched <= 0;
            relu_latched <= 0;

            accumulator_results <= 0;
            simd_results <= 0;

            done <= 0;
            result_valid <= 0;

        end else begin

            core_start <= 0;
            done <= 0;
            result_valid <= 0;

            if (!start)
                start_armed <= 1;

            // ------------------------------------------------
            // ACCEPT NEW JOB
            // ------------------------------------------------

            if (start && start_armed) begin

                start_armed <= 0;

                if (job_active || core_busy || core_start) begin
                    error_sticky <= 1;
                end

                else if (k_tiles_total == 0 ||
                         acc_base_addr > 12) begin
                    error_sticky <= 1;
                end

                else begin

                    acc_bank_latched <= acc_bank;
                    acc_base_latched <= acc_base_addr;
                    k_tiles_latched <= k_tiles_total;

                    bias_latched <= bias_in;
                    multiplier_latched <= multiplier_in;
                    shift_latched <= shift_in;
                    relu_latched <= relu_enable;

                    accumulator_results <= 0;
                    simd_results <= 0;

                    error_sticky <= 0;
                    job_active <= 1;
                    core_start <= 1;

                end
            end

            // ------------------------------------------------
            // CAPTURE ACCUMULATOR RESULTS
            // ------------------------------------------------

            if (core_done) begin
                accumulator_results <= core_results;
            end

            // ------------------------------------------------
            // COMPLETE ONLY AFTER SIMD PIPELINE FINISHES
            // ------------------------------------------------

            if (simd_out_valid) begin

                simd_results <= pipeline_results;

                job_active <= 0;

                done <= 1;
                result_valid <= 1;

            end

            if (core_error)
                error_sticky <= 1;

        end
    end

endmodule