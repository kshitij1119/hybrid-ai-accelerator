`timescale 1ns/1ps

module accelerator_top (
    input wire clk,
    input wire rst,

    // Host activation-buffer write interface
    input wire act_wr_en,
    input wire act_wr_bank,
    input wire [1:0] act_wr_addr,
    input wire [31:0] act_wr_data,

    // Host weight-buffer write interface
    input wire weight_wr_en,
    input wire weight_wr_bank,
    input wire [1:0] weight_wr_addr,
    input wire [31:0] weight_wr_data,

    // Processing command
    input wire start,
    input wire act_bank,
    input wire weight_bank,
    input wire [1:0] act_addr,

    // Accumulator configuration
    input wire acc_bank,
    input wire [3:0] acc_base_addr,

    // SIMD configuration
    input wire [127:0] bias_in,
    input wire [127:0] multiplier_in,
    input wire [23:0] shift_in,
    input wire [3:0] relu_enable,

    // Accumulator read interface
    input wire acc_rd_en,
    input wire acc_rd_bank,
    input wire [3:0] acc_rd_addr,
    output wire signed [31:0] acc_rd_data,
    output wire acc_rd_valid,

    // Status
    output reg busy,
    output reg done,
    output reg error,

    // Results
    output reg [127:0] accumulator_results,
    output wire [31:0] simd_results,

    // Debug
    output wire [127:0] weights_active_debug
);

    // ------------------------------------------------
    // FSM
    // ------------------------------------------------

    localparam IDLE       = 4'd0;
    localparam W_READ     = 4'd1;
    localparam W_CAPTURE  = 4'd2;
    localparam W_LOAD     = 4'd3;
    localparam W_COMMIT   = 4'd4;
    localparam A_READ     = 4'd5;
    localparam A_CAPTURE  = 4'd6;
    localparam FEED       = 4'd7;
    localparam WAIT_RESULT= 4'd8;
    localparam ACC_WRITE  = 4'd9;
    localparam COMPLETE   = 4'd10;

    reg [3:0] state;

    reg [1:0] word_count;
    reg [1:0] write_count;

    reg selected_act_bank;
    reg selected_weight_bank;
    reg selected_acc_bank;
    reg [1:0] selected_act_addr;
    reg [3:0] selected_acc_addr;

    reg [127:0] weight_pack;
    reg [31:0] activation_word;
    reg [127:0] result_pack;

    reg [127:0] bias_reg;
    reg [127:0] multiplier_reg;
    reg [23:0] shift_reg;
    reg [3:0] relu_reg;

    // ------------------------------------------------
    // Activation buffer
    // ------------------------------------------------

    reg act_rd_en;
    wire [31:0] act_rd_data;
    wire act_rd_valid;

    activation_buffer activation_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(act_wr_en),
        .wr_bank(act_wr_bank),
        .wr_addr(act_wr_addr),
        .wr_data(act_wr_data),

        .rd_en(act_rd_en),
        .rd_bank(selected_act_bank),
        .rd_addr(selected_act_addr),

        .rd_data(act_rd_data),
        .rd_valid(act_rd_valid)
    );

    // ------------------------------------------------
    // Weight buffer
    // ------------------------------------------------

    reg weight_rd_en;
    wire [31:0] weight_rd_data;
    wire weight_rd_valid;

    weight_buffer weight_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(weight_wr_en),
        .wr_bank(weight_wr_bank),
        .wr_addr(weight_wr_addr),
        .wr_data(weight_wr_data),

        .rd_en(weight_rd_en),
        .rd_bank(selected_weight_bank),
        .rd_addr(word_count),

        .rd_data(weight_rd_data),
        .rd_valid(weight_rd_valid)
    );

    // ------------------------------------------------
    // Systolic array
    // ------------------------------------------------

    reg weight_load;
    reg weight_commit;
    reg input_valid;

    wire [127:0] array_outputs;
    wire array_output_valid;

    wire [127:0] shadow_debug;

    systolic_array systolic_unit (
        .clk(clk),
        .rst(rst),

        .weight_load(weight_load),
        .weight_commit(weight_commit),
        .weights_in(weight_pack),

        .activation_in(activation_word),
        .input_valid(input_valid),

        .outputs(array_outputs),
        .output_valid(array_output_valid),

        .weights_active_debug(weights_active_debug),
        .weights_shadow_debug(shadow_debug)
    );

    // ------------------------------------------------
    // Accumulator buffer
    // ------------------------------------------------

    reg acc_wr_en;
    reg [3:0] acc_wr_addr;
    reg signed [31:0] acc_wr_data;

    accumulator_buffer accumulator_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(acc_wr_en),
        .wr_bank(selected_acc_bank),
        .wr_addr(acc_wr_addr),
        .wr_data(acc_wr_data),

        .rd_en(acc_rd_en),
        .rd_bank(acc_rd_bank),
        .rd_addr(acc_rd_addr),

        .rd_data(acc_rd_data),
        .rd_valid(acc_rd_valid)
    );

    // ------------------------------------------------
    // SIMD postprocessing
    // ------------------------------------------------

    simd_postprocess simd_unit (
        .accumulator_in(accumulator_results),
        .bias_in(bias_reg),
        .multiplier_in(multiplier_reg),
        .shift_in(shift_reg),
        .relu_enable(relu_reg),

        .output_data(simd_results)
    );

    // ------------------------------------------------
    // Memory control
    // ------------------------------------------------

    always @(*) begin

        act_rd_en = 1'b0;
        weight_rd_en = 1'b0;

        acc_wr_en = 1'b0;
        acc_wr_addr = 4'd0;
        acc_wr_data = 32'sd0;

        if (state == W_READ)
            weight_rd_en = 1'b1;

        if (state == A_READ)
            act_rd_en = 1'b1;

        if (state == ACC_WRITE) begin
            acc_wr_en = 1'b1;
            acc_wr_addr = selected_acc_addr + write_count;
            acc_wr_data = result_pack[write_count*32 +: 32];
        end

    end

    // ------------------------------------------------
    // Main controller
    // ------------------------------------------------

    always @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

            word_count <= 0;
            write_count <= 0;

            selected_act_bank <= 0;
            selected_weight_bank <= 0;
            selected_acc_bank <= 0;

            selected_act_addr <= 0;
            selected_acc_addr <= 0;

            weight_pack <= 0;
            activation_word <= 0;
            result_pack <= 0;
            accumulator_results <= 0;

            bias_reg <= 0;
            multiplier_reg <= 0;
            shift_reg <= 0;
            relu_reg <= 0;

            weight_load <= 0;
            weight_commit <= 0;
            input_valid <= 0;

            busy <= 0;
            done <= 0;
            error <= 0;

        end else begin

            // Default pulse outputs
            weight_load <= 0;
            weight_commit <= 0;
            input_valid <= 0;
            done <= 0;
            error <= 0;

            case (state)

                // ------------------------------------
                IDLE: begin

                    busy <= 0;

                    if (start) begin

                        if (acc_base_addr > 4'd12) begin
                            error <= 1;
                        end else begin

                            selected_act_bank <= act_bank;
                            selected_weight_bank <= weight_bank;
                            selected_acc_bank <= acc_bank;

                            selected_act_addr <= act_addr;

                            selected_acc_addr <= acc_base_addr;

                            bias_reg <= bias_in;
                            multiplier_reg <= multiplier_in;
                            shift_reg <= shift_in;
                            relu_reg <= relu_enable;

                            word_count <= 0;
                            write_count <= 0;

                            weight_pack <= 0;
                            accumulator_results <= 0;

                            busy <= 1;
                            state <= W_READ;

                        end

                    end

                end

                // ------------------------------------
                W_READ: begin
                    state <= W_CAPTURE;
                end

                // ------------------------------------
                W_CAPTURE: begin

                    if (weight_rd_valid) begin

                        weight_pack[
                            word_count*32 +: 32
                        ] <= weight_rd_data;

                        if (word_count == 3) begin
                            state <= W_LOAD;
                        end else begin
                            word_count <= word_count + 1'b1;
                            state <= W_READ;
                        end

                    end

                end

                // ------------------------------------
                W_LOAD: begin
                    weight_load <= 1;
                    state <= W_COMMIT;
                end

                // ------------------------------------
                W_COMMIT: begin
                    weight_commit <= 1;
                    state <= A_READ;
                end

                // ------------------------------------
                A_READ: begin
                    state <= A_CAPTURE;
                end

                // ------------------------------------
                A_CAPTURE: begin

                    if (act_rd_valid) begin
                        activation_word <= act_rd_data;
                        state <= FEED;
                    end

                end

                // ------------------------------------
                FEED: begin
                    input_valid <= 1;
                    state <= WAIT_RESULT;
                end

                // ------------------------------------
                WAIT_RESULT: begin

                    if (array_output_valid) begin

                        result_pack <= array_outputs;
                        accumulator_results <= array_outputs;

                        write_count <= 0;
                        state <= ACC_WRITE;

                    end

                end

                // ------------------------------------
                ACC_WRITE: begin

                    if (write_count == 3) begin
                        state <= COMPLETE;
                    end else begin
                        write_count <= write_count + 1'b1;
                    end

                end

                // ------------------------------------
                COMPLETE: begin

                    busy <= 0;
                    done <= 1;
                    state <= IDLE;

                end

                // ------------------------------------
                default: begin
                    state <= IDLE;
                    busy <= 0;
                    error <= 1;
                end

            endcase

        end

    end

endmodule
