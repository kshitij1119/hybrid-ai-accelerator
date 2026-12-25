`timescale 1ns/1ps

module k_tile_accumulator_controller (
    input wire clk,
    input wire rst,

    // Job configuration
    input wire start,
    input wire bank,
    input wire [3:0] base_addr,
    input wire [7:0] k_tiles_total,

    // Incoming K tile
    input wire tile_valid,
    output wire tile_ready,
    input wire [127:0] tile_weights,
    input wire [31:0] tile_activation,

    // Status
    output reg busy,
    output reg done,
    output reg error,

    // Final accumulated results
    output reg [127:0] final_results
);

    localparam IDLE       = 4'd0;
    localparam WAIT_TILE  = 4'd1;
    localparam READ_REQ   = 4'd2;
    localparam READ_WAIT  = 4'd3;
    localparam READ_CAP   = 4'd4;
    localparam LOAD_W     = 4'd5;
    localparam COMMIT_W   = 4'd6;
    localparam FEED       = 4'd7;
    localparam WAIT_MAC   = 4'd8;
    localparam WRITE_ACC  = 4'd9;
    localparam FINISH     = 4'd10;

    reg [3:0] state;

    reg selected_bank;
    reg [3:0] selected_base;

    reg [7:0] total_tiles;
    reg [7:0] tile_count;

    reg [1:0] index;

    reg [127:0] weights_reg;
    reg [31:0] activation_reg;
    reg [127:0] seed_reg;
    reg [127:0] result_reg;

    // Accumulator buffer interface
    reg acc_rd_en;
    reg [3:0] acc_rd_addr;

    wire signed [31:0] acc_rd_data;
    wire acc_rd_valid;

    reg acc_wr_en;
    reg [3:0] acc_wr_addr;
    reg signed [31:0] acc_wr_data;

    accumulator_buffer accumulator_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(acc_wr_en),
        .wr_bank(selected_bank),
        .wr_addr(acc_wr_addr),
        .wr_data(acc_wr_data),

        .rd_en(acc_rd_en),
        .rd_bank(selected_bank),
        .rd_addr(acc_rd_addr),

        .rd_data(acc_rd_data),
        .rd_valid(acc_rd_valid)
    );

    // Systolic array interface
    reg weight_load;
    reg weight_commit;
    reg input_valid;

    wire [127:0] array_outputs;
    wire array_output_valid;

    wire [127:0] active_debug;
    wire [127:0] shadow_debug;

    systolic_array_accum systolic_unit (
        .clk(clk),
        .rst(rst),

        .weight_load(weight_load),
        .weight_commit(weight_commit),
        .weights_in(weights_reg),

        .activation_in(activation_reg),
        .psum_seed(seed_reg),
        .input_valid(input_valid),

        .outputs(array_outputs),
        .output_valid(array_output_valid),

        .weights_active_debug(active_debug),
        .weights_shadow_debug(shadow_debug)
    );

    assign tile_ready = (state == WAIT_TILE);

    // Memory control
    always @(*) begin
        acc_rd_en = 1'b0;
        acc_rd_addr = 4'd0;

        acc_wr_en = 1'b0;
        acc_wr_addr = 4'd0;
        acc_wr_data = 32'sd0;

        if (state == READ_REQ) begin
            acc_rd_en = 1'b1;
            acc_rd_addr = selected_base + index;
        end

        if (state == WRITE_ACC) begin
            acc_wr_en = 1'b1;
            acc_wr_addr = selected_base + index;
            acc_wr_data = result_reg[index*32 +: 32];
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            state <= IDLE;

            selected_bank <= 0;
            selected_base <= 0;

            total_tiles <= 0;
            tile_count <= 0;
            index <= 0;

            weights_reg <= 0;
            activation_reg <= 0;
            seed_reg <= 0;
            result_reg <= 0;
            final_results <= 0;

            weight_load <= 0;
            weight_commit <= 0;
            input_valid <= 0;

            busy <= 0;
            done <= 0;
            error <= 0;
        end
        else begin
            weight_load <= 0;
            weight_commit <= 0;
            input_valid <= 0;
            done <= 0;
            error <= 0;

            case (state)

                IDLE: begin
                    busy <= 0;

                    if (start) begin
                        if ((base_addr > 4'd12) ||
                            (k_tiles_total == 0)) begin
                            error <= 1;
                        end
                        else begin
                            selected_bank <= bank;
                            selected_base <= base_addr;
                            total_tiles <= k_tiles_total;
                            tile_count <= 0;

                            seed_reg <= 0;
                            final_results <= 0;

                            busy <= 1;
                            state <= WAIT_TILE;
                        end
                    end
                end

                WAIT_TILE: begin
                    if (tile_valid) begin
                        weights_reg <= tile_weights;
                        activation_reg <= tile_activation;

                        if (tile_count == 0) begin
                            seed_reg <= 0;
                            state <= LOAD_W;
                        end
                        else begin
                            index <= 0;
                            state <= READ_REQ;
                        end
                    end
                end

                READ_REQ: begin
                    state <= READ_WAIT;
                end

                READ_WAIT: begin
                    if (acc_rd_valid)
                        state <= READ_CAP;
                end

                READ_CAP: begin
                    seed_reg[index*32 +: 32] <= acc_rd_data;

                    if (index == 3) begin
                        index <= 0;
                        state <= LOAD_W;
                    end
                    else begin
                        index <= index + 1'b1;
                        state <= READ_REQ;
                    end
                end

                LOAD_W: begin
                    weight_load <= 1;
                    state <= COMMIT_W;
                end

                COMMIT_W: begin
                    weight_commit <= 1;
                    state <= FEED;
                end

                FEED: begin
                    input_valid <= 1;
                    state <= WAIT_MAC;
                end

                WAIT_MAC: begin
                    if (array_output_valid) begin
                        result_reg <= array_outputs;
                        final_results <= array_outputs;

                        index <= 0;
                        state <= WRITE_ACC;
                    end
                end

                WRITE_ACC: begin
                    if (index == 3) begin
                        tile_count <= tile_count + 1'b1;

                        if (tile_count == total_tiles - 1'b1)
                            state <= FINISH;
                        else
                            state <= WAIT_TILE;
                    end
                    else begin
                        index <= index + 1'b1;
                    end
                end

                FINISH: begin
                    busy <= 0;
                    done <= 1;
                    state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                    busy <= 0;
                    error <= 1;
                end

            endcase
        end
    end

endmodule