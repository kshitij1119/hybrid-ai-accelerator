`timescale 1ns / 1ps

module accelerator_axis_stream_bridge (

    input wire clk,
    input wire rst,

    // --------------------------------------------------------
    // JOB CONFIGURATION
    // --------------------------------------------------------

    input wire start,
    input wire [7:0] k_tiles_total,

    // --------------------------------------------------------
    // AXI4-STREAM INPUT
    // --------------------------------------------------------

    input wire [31:0] s_axis_tdata,
    input wire s_axis_tvalid,
    output wire s_axis_tready,
    input wire s_axis_tlast,

    // --------------------------------------------------------
    // EXISTING ACCELERATOR TILE INTERFACE
    // --------------------------------------------------------

    output wire tile_valid,
    input wire tile_ready,

    output reg [127:0] tile_weights,
    output reg [31:0] tile_activation,

    output reg input_done,

    // --------------------------------------------------------
    // EXISTING ACCELERATOR RESULT INTERFACE
    // --------------------------------------------------------

    input wire core_result_valid,
    input wire [31:0] core_result_data,

    // --------------------------------------------------------
    // AXI4-STREAM OUTPUT
    // --------------------------------------------------------

    output reg [31:0] m_axis_tdata,
    output reg m_axis_tvalid,
    input wire m_axis_tready,

    output wire m_axis_tlast,
    output wire [3:0] m_axis_tkeep,

    // --------------------------------------------------------
    // ERROR STATUS
    // --------------------------------------------------------

    output reg stream_error,
    output reg output_error

);

    // ========================================================
    // INPUT STREAM STATE
    // ========================================================

    localparam STATE_IDLE      = 2'd0;
    localparam STATE_COLLECT   = 2'd1;
    localparam STATE_WAIT_TILE = 2'd2;
    localparam STATE_COMPLETE  = 2'd3;

    reg [1:0] state;

    reg [7:0] tiles_expected;
    reg [7:0] tile_index;

    reg [2:0] word_index;

    // ========================================================
    // AXI INPUT HANDSHAKE
    // ========================================================

    assign s_axis_tready =
        (state == STATE_COLLECT) &&
        !stream_error;

    // ========================================================
    // TILE INTERFACE
    // ========================================================

    assign tile_valid =
        (state == STATE_WAIT_TILE);

    // ========================================================
    // AXI OUTPUT INTERFACE
    // ========================================================

    assign m_axis_tlast = 1'b1;

    assign m_axis_tkeep = 4'b1111;

    // ========================================================
    // MAIN SEQUENTIAL LOGIC
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            state <= STATE_IDLE;

            tiles_expected <= 0;
            tile_index <= 0;
            word_index <= 0;

            tile_weights <= 0;
            tile_activation <= 0;

            input_done <= 0;

            stream_error <= 0;
            output_error <= 0;

            m_axis_tdata <= 0;
            m_axis_tvalid <= 0;

        end

        else begin

            // =================================================
            // START NEW JOB
            // =================================================

            if (start) begin

                if (state == STATE_IDLE ||
                    state == STATE_COMPLETE) begin

                    if (k_tiles_total == 0) begin

                        stream_error <= 1'b1;
                        state <= STATE_IDLE;

                    end

                    else begin

                        state <= STATE_COLLECT;

                        tiles_expected <= k_tiles_total;

                        tile_index <= 0;
                        word_index <= 0;

                        tile_weights <= 0;
                        tile_activation <= 0;

                        input_done <= 0;

                        stream_error <= 0;
                        output_error <= 0;

                    end

                end

                else begin

                    stream_error <= 1'b1;

                end

            end

            // =================================================
            // INPUT STREAM COLLECTION
            // =================================================

            if (state == STATE_COLLECT &&
                s_axis_tvalid &&
                s_axis_tready) begin

                // Check TLAST position.
                //
                // TLAST must only be asserted on:
                // final word of final tile.

                if (
                    s_axis_tlast !==
                    (
                        (tile_index == tiles_expected - 1) &&
                        (word_index == 3'd4)
                    )
                ) begin

                    stream_error <= 1'b1;

                    state <= STATE_IDLE;

                end

                else begin

                    case (word_index)

                        // -------------------------------------
                        // WORD 0: ACTIVATION
                        // -------------------------------------

                        3'd0: begin

                            tile_activation <= s_axis_tdata;

                            word_index <= 3'd1;

                        end

                        // -------------------------------------
                        // WORD 1: WEIGHT BYTES 0-3
                        // -------------------------------------

                        3'd1: begin

                            tile_weights[31:0] <= s_axis_tdata;

                            word_index <= 3'd2;

                        end

                        // -------------------------------------
                        // WORD 2: WEIGHT BYTES 4-7
                        // -------------------------------------

                        3'd2: begin

                            tile_weights[63:32] <= s_axis_tdata;

                            word_index <= 3'd3;

                        end

                        // -------------------------------------
                        // WORD 3: WEIGHT BYTES 8-11
                        // -------------------------------------

                        3'd3: begin

                            tile_weights[95:64] <= s_axis_tdata;

                            word_index <= 3'd4;

                        end

                        // -------------------------------------
                        // WORD 4: WEIGHT BYTES 12-15
                        // -------------------------------------

                        3'd4: begin

                            tile_weights[127:96] <= s_axis_tdata;

                            state <= STATE_WAIT_TILE;

                        end

                        default: begin

                            stream_error <= 1'b1;

                            state <= STATE_IDLE;

                        end

                    endcase

                end

            end

            // =================================================
            // WAIT FOR ACCELERATOR TO ACCEPT TILE
            // =================================================

            if (state == STATE_WAIT_TILE &&
                tile_ready) begin

                if (tile_index == tiles_expected - 1) begin

                    state <= STATE_COMPLETE;

                    input_done <= 1'b1;

                end

                else begin

                    tile_index <= tile_index + 1'b1;

                    word_index <= 0;

                    state <= STATE_COLLECT;

                end

            end

            // =================================================
            // OUTPUT STREAM
            // =================================================

            // Consume previously pending output.

            if (m_axis_tvalid && m_axis_tready) begin

                m_axis_tvalid <= 1'b0;

            end

            // Capture new accelerator result.

            if (core_result_valid) begin

                if (!m_axis_tvalid || m_axis_tready) begin

                    m_axis_tdata <= core_result_data;

                    m_axis_tvalid <= 1'b1;

                end

                else begin

                    // Previous result has not been accepted.

                    output_error <= 1'b1;

                end

            end

        end

    end

endmodule