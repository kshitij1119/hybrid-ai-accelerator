`timescale 1ns / 1ps

module uart_packet_dispatcher (

    input wire clk,
    input wire rst,

    // UART packet receiver interface
    input wire [7:0] packet_command,
    input wire [7:0] packet_length,
    input wire [159:0] packet_payload,
    input wire packet_valid,

    // AXI4-Lite master packet interface
    output wire [7:0] lite_packet_command,
    output wire [7:0] lite_packet_length,
    output wire [159:0] lite_packet_payload,
    output wire lite_packet_valid,

    // AXI4-Stream master packet interface
    output wire [7:0] stream_packet_command,
    output wire [7:0] stream_packet_length,
    output wire [159:0] stream_packet_payload,
    output wire stream_packet_valid,

    // Unsupported command reporting
    output reg unsupported_command

);

    // ========================================================
    // COMMAND DEFINITIONS
    // ========================================================

    localparam CMD_AXI_WRITE = 8'h01;
    localparam CMD_AXI_READ  = 8'h02;
    localparam CMD_TILE      = 8'h10;

    // ========================================================
    // COMMAND ROUTING
    // ========================================================

    assign lite_packet_command  = packet_command;
    assign lite_packet_length   = packet_length;
    assign lite_packet_payload  = packet_payload;

    assign stream_packet_command = packet_command;
    assign stream_packet_length  = packet_length;
    assign stream_packet_payload = packet_payload;

    assign lite_packet_valid =
        packet_valid &&
        (
            packet_command == CMD_AXI_WRITE ||
            packet_command == CMD_AXI_READ
        );

    assign stream_packet_valid =
        packet_valid &&
        (packet_command == CMD_TILE);

    // ========================================================
    // UNSUPPORTED COMMAND DETECTION
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            unsupported_command <= 1'b0;

        end

        else begin

            unsupported_command <=
                packet_valid &&
                !(
                    packet_command == CMD_AXI_WRITE ||
                    packet_command == CMD_AXI_READ  ||
                    packet_command == CMD_TILE
                );

        end

    end

endmodule