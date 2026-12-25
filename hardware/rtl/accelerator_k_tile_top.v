
`timescale 1ns/1ps

module accelerator_k_tile_top (
    input wire clk,
    input wire rst,

    // Host activation buffer write
    input wire act_wr_en,
    input wire act_wr_bank,
    input wire [1:0] act_wr_addr,
    input wire [31:0] act_wr_data,

    // Host weight buffer write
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

    output wire tile_ready,

    // Status
    output wire busy,
    output reg done,
    output reg error,

    // Results
    output wire [127:0] final_results
);

    localparam IDLE         = 4'd0;
    localparam START_CTRL   = 4'd1;
    localparam WAIT_READY   = 4'd2;
    localparam READ_ACT     = 4'd3;
    localparam CAP_ACT      = 4'd4;
    localparam READ_WEIGHT  = 4'd5;
    localparam CAP_WEIGHT   = 4'd6;
    localparam SEND_TILE    = 4'd7;
    localparam WAIT_ACCEPT  = 4'd8;
    localparam WAIT_NEXT    = 4'd9;
    localparam FINISH       = 4'd10;
    localparam ERROR_STATE  = 4'd11;

    reg [3:0] state;

    reg ctrl_start;
    reg ctrl_tile_valid;

    reg [31:0] activation_latch;
    reg [127:0] weight_latch;

    reg [1:0] weight_index;

    reg selected_act_bank_latch;
    reg [1:0] selected_act_addr_latch;
    reg selected_weight_bank_latch;

    wire act_rd_en;
    wire weight_rd_en;

    wire [31:0] act_rd_data;
    wire [31:0] weight_rd_data;

    wire ctrl_tile_ready;
    wire ctrl_busy;
    wire ctrl_done;
    wire ctrl_error;

    reg [3:0] acc_base_addr_latch;
    reg [7:0] k_tiles_total_latch;
    reg acc_bank_latch;

    // ------------------------------------------------
    // Activation buffer read control
    // ------------------------------------------------

    assign act_rd_en = (state == READ_ACT);

    activation_buffer activation_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(act_wr_en),
        .wr_bank(act_wr_bank),
        .wr_addr(act_wr_addr),
        .wr_data(act_wr_data),

        .rd_en(act_rd_en),
        .rd_bank(selected_act_bank_latch),
        .rd_addr(selected_act_addr_latch),
        .rd_data(act_rd_data)
    );

    // ------------------------------------------------
    // Weight buffer read control
    // ------------------------------------------------

    assign weight_rd_en = (state == READ_WEIGHT);

    weight_buffer weight_memory (
        .clk(clk),
        .rst(rst),

        .wr_en(weight_wr_en),
        .wr_bank(weight_wr_bank),
        .wr_addr(weight_wr_addr),
        .wr_data(weight_wr_data),

        .rd_en(weight_rd_en),
        .rd_bank(selected_weight_bank_latch),
        .rd_addr(weight_index),
        .rd_data(weight_rd_data)
    );

    // ------------------------------------------------
    // K-tile accumulator controller
    // ------------------------------------------------

    k_tile_accumulator_controller k_tile_controller (
        .clk(clk),
        .rst(rst),

        .start(ctrl_start),
        .bank(acc_bank_latch),
        .base_addr(acc_base_addr_latch),
        .k_tiles_total(k_tiles_total_latch),

        .tile_valid(ctrl_tile_valid),
        .tile_ready(ctrl_tile_ready),

        .tile_weights(weight_latch),
        .tile_activation(activation_latch),

        .busy(ctrl_busy),
        .done(ctrl_done),
        .error(ctrl_error),

        .final_results(final_results)
    );

    assign busy = (state != IDLE) &&
                  (state != FINISH) &&
                  (state != ERROR_STATE);

    assign tile_ready = (state == WAIT_READY);

    // ------------------------------------------------
    // Integration FSM
    // ------------------------------------------------

    always @(posedge clk) begin

        if (rst) begin
            state <= IDLE;

            ctrl_start <= 1'b0;
            ctrl_tile_valid <= 1'b0;

            activation_latch <= 32'd0;
            weight_latch <= 128'd0;

            weight_index <= 2'd0;

            selected_act_bank_latch <= 1'b0;
            selected_act_addr_latch <= 2'd0;
            selected_weight_bank_latch <= 1'b0;

            acc_base_addr_latch <= 4'd0;
            k_tiles_total_latch <= 8'd0;
            acc_bank_latch <= 1'b0;

            done <= 1'b0;
            error <= 1'b0;
        end

        else begin

            ctrl_start <= 1'b0;
            ctrl_tile_valid <= 1'b0;

            case (state)

                IDLE: begin
                    done <= 1'b0;
                    error <= 1'b0;

                    if (start) begin
                        acc_bank_latch <= acc_bank;
                        acc_base_addr_latch <= acc_base_addr;
                        k_tiles_total_latch <= k_tiles_total;

                        if (k_tiles_total == 0 ||
                            acc_base_addr > 12) begin
                            error <= 1'b1;
                            state <= ERROR_STATE;
                        end
                        else begin
                            ctrl_start <= 1'b1;
                            state <= START_CTRL;
                        end
                    end
                end

                START_CTRL: begin
                    state <= WAIT_READY;
                end

                WAIT_READY: begin
                    if (ctrl_error) begin
                        error <= 1'b1;
                        state <= ERROR_STATE;
                    end
                    else if (ctrl_done) begin
                        state <= FINISH;
                    end
                    else if (tile_submit && ctrl_tile_ready) begin

                        selected_act_bank_latch <= selected_act_bank;
                        selected_act_addr_latch <= selected_act_addr;
                        selected_weight_bank_latch <= selected_weight_bank;

                        weight_index <= 2'd0;

                        state <= READ_ACT;
                    end
                end

                READ_ACT: begin
                    state <= CAP_ACT;
                end

                CAP_ACT: begin
                    activation_latch <= act_rd_data;
                    weight_index <= 2'd0;
                    state <= READ_WEIGHT;
                end

                READ_WEIGHT: begin
                    state <= CAP_WEIGHT;
                end

                CAP_WEIGHT: begin
                    weight_latch[
                        weight_index * 32 +: 32
                    ] <= weight_rd_data;

                    if (weight_index == 2'd3) begin
                        state <= SEND_TILE;
                    end
                    else begin
                        weight_index <= weight_index + 1'b1;
                        state <= READ_WEIGHT;
                    end
                end

                SEND_TILE: begin
                    ctrl_tile_valid <= 1'b1;
                    state <= WAIT_ACCEPT;
                end

                WAIT_ACCEPT: begin
                    if (!ctrl_tile_ready)
                        state <= WAIT_NEXT;
                end

                WAIT_NEXT: begin
                    if (ctrl_error) begin
                        error <= 1'b1;
                        state <= ERROR_STATE;
                    end
                    else if (ctrl_done) begin
                        state <= FINISH;
                    end
                    else if (ctrl_tile_ready) begin
                        state <= WAIT_READY;
                    end
                end

                FINISH: begin
                    done <= 1'b1;
                    state <= IDLE;
                end

                ERROR_STATE: begin
                    error <= 1'b1;

                    if (!start)
                        state <= IDLE;
                end

                default: begin
                    state <= IDLE;
                end

            endcase
        end
    end

endmodule