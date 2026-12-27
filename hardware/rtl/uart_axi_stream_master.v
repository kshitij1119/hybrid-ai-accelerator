`timescale 1ns / 1ps

module uart_axi_stream_master (

    input wire clk,
    input wire rst,

    // --------------------------------------------------------
    // JOB CONTROL
    // --------------------------------------------------------

    input wire job_start,
    input wire [7:0] k_tiles_total,

    output reg busy,
    output reg done,
    output reg command_error,

    // --------------------------------------------------------
    // UART PACKET INTERFACE
    // --------------------------------------------------------

    input wire [7:0] packet_command,
    input wire [7:0] packet_length,
    input wire [159:0] packet_payload,
    input wire packet_valid,

    // --------------------------------------------------------
    // AXI4-STREAM MASTER
    // --------------------------------------------------------

    output reg [31:0] m_axis_tdata,
    output reg m_axis_tvalid,
    input wire m_axis_tready,
    output reg m_axis_tlast

);

    // ========================================================
    // FSM
    // ========================================================

    localparam IDLE        = 3'd0;
    localparam WAIT_PACKET = 3'd1;
    localparam SEND_WORD   = 3'd2;
    localparam COMPLETE    = 3'd3;

    reg [2:0] state;

    // ========================================================
    // TILE TRACKING
    // ========================================================

    reg [7:0] tiles_expected;
    reg [7:0] tile_index;

    reg [2:0] word_index;

    // Five 32-bit transfers:
    // 0 = activation
    // 1 = weight [31:0]
    // 2 = weight [63:32]
    // 3 = weight [95:64]
    // 4 = weight [127:96]

    reg [159:0] tile_data;

    wire final_tile;
    wire final_word;

    assign final_tile =
        (tile_index == tiles_expected - 1'b1);

    assign final_word =
        (word_index == 3'd4);

    // ========================================================
    // MAIN FSM
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

            busy <= 1'b0;
            done <= 1'b0;
            command_error <= 1'b0;

            tiles_expected <= 0;
            tile_index <= 0;
            word_index <= 0;

            tile_data <= 0;

            m_axis_tdata <= 0;
            m_axis_tvalid <= 0;
            m_axis_tlast <= 0;

        end

        else begin

            // Default pulse outputs.

            done <= 1'b0;

            case (state)

                // ============================================
                // IDLE
                // ============================================

                IDLE: begin

                    busy <= 1'b0;

                    m_axis_tvalid <= 1'b0;
                    m_axis_tlast <= 1'b0;

                    if (job_start) begin

                        if (k_tiles_total == 0) begin

                            command_error <= 1'b1;

                        end

                        else begin

                            tiles_expected <= k_tiles_total;

                            tile_index <= 0;
                            word_index <= 0;

                            command_error <= 1'b0;

                            busy <= 1'b1;

                            state <= WAIT_PACKET;

                        end

                    end

                end

                // ============================================
                // WAIT FOR TILE PACKET
                // ============================================

                WAIT_PACKET: begin

                    busy <= 1'b1;

                    if (packet_valid) begin

                        if (
                            packet_command == 8'h10 &&
                            packet_length == 8'd20
                        ) begin

                            // Capture complete tile payload.

                            tile_data <= packet_payload;

                            word_index <= 0;

                            // First transfer is activation.

                            m_axis_tdata <= packet_payload[31:0];

                            m_axis_tvalid <= 1'b1;

                            m_axis_tlast <=
                                (final_tile && 1'b0);

                            state <= SEND_WORD;

                        end

                        else begin

                            command_error <= 1'b1;

                        end

                    end

                end

                // ============================================
                // SEND AXI4-STREAM WORDS
                // ============================================

                SEND_WORD: begin

                    busy <= 1'b1;

                    // Advance only on a successful handshake.

                    if (m_axis_tvalid && m_axis_tready) begin

                        if (final_word) begin

                            m_axis_tvalid <= 1'b0;
                            m_axis_tlast <= 1'b0;

                            if (final_tile) begin

                                state <= COMPLETE;

                            end

                            else begin

                                tile_index <= tile_index + 1'b1;

                                word_index <= 0;

                                state <= WAIT_PACKET;

                            end

                        end

                        else begin

                            word_index <= word_index + 1'b1;

                            case (word_index + 1'b1)

                                3'd1: begin
                                    m_axis_tdata <= tile_data[63:32];
                                end

                                3'd2: begin
                                    m_axis_tdata <= tile_data[95:64];
                                end

                                3'd3: begin
                                    m_axis_tdata <= tile_data[127:96];
                                end

                                3'd4: begin
                                    m_axis_tdata <= tile_data[159:128];
                                end

                                default: begin
                                    m_axis_tdata <= 0;
                                end

                            endcase

                            // TLAST only on fifth word
                            // of final tile.

                            m_axis_tlast <=
                                (final_tile &&
                                 ((word_index + 1'b1) == 3'd4));

                        end

                    end

                end

                // ============================================
                // JOB COMPLETE
                // ============================================

                COMPLETE: begin

                    busy <= 1'b0;

                    m_axis_tvalid <= 1'b0;
                    m_axis_tlast <= 1'b0;

                    done <= 1'b1;

                    state <= IDLE;

                end

                default: begin

                    state <= IDLE;

                    busy <= 1'b0;

                    m_axis_tvalid <= 1'b0;
                    m_axis_tlast <= 1'b0;

                    command_error <= 1'b1;

                end

            endcase

        end

    end

endmodule