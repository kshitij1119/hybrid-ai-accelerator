`timescale 1ns / 1ps

module uart_packet_rx #(
    parameter integer MAX_PAYLOAD = 20
)(
    input wire clk,
    input wire rst,

    input wire [7:0] byte_data,
    input wire byte_valid,

    output reg [7:0] packet_command,
    output reg [7:0] packet_length,
    output reg [MAX_PAYLOAD*8-1:0] packet_payload,

    output reg packet_valid,
    output reg packet_error
);

    localparam IDLE    = 3'd0;
    localparam COMMAND = 3'd1;
    localparam LENGTH  = 3'd2;
    localparam PAYLOAD = 3'd3;
    localparam CHECK   = 3'd4;

    reg [2:0] state;

    reg [7:0] command_reg;
    reg [7:0] length_reg;
    reg [7:0] checksum;

    reg [7:0] payload_mem [0:MAX_PAYLOAD-1];

    reg [7:0] byte_count;

    integer i;

    always @(posedge clk) begin

        if (rst) begin

            state          <= IDLE;
            command_reg    <= 0;
            length_reg     <= 0;
            checksum       <= 0;
            byte_count     <= 0;

            packet_command <= 0;
            packet_length  <= 0;
            packet_payload <= 0;

            packet_valid   <= 0;
            packet_error   <= 0;

            for (i = 0; i < MAX_PAYLOAD; i = i + 1)
                payload_mem[i] <= 0;

        end else begin

            packet_valid <= 1'b0;
            packet_error <= 1'b0;

            if (byte_valid) begin

                case (state)

                    // ----------------------------------------
                    // WAIT FOR SYNC
                    // ----------------------------------------

                    IDLE: begin

                        if (byte_data == 8'hA5) begin
                            state <= COMMAND;
                        end

                    end

                    // ----------------------------------------
                    // COMMAND
                    // ----------------------------------------

                    COMMAND: begin

                        command_reg <= byte_data;
                        checksum <= byte_data;

                        state <= LENGTH;

                    end

                    // ----------------------------------------
                    // LENGTH
                    // ----------------------------------------

                    LENGTH: begin

                        if (
                            (
                                command_reg == 8'h01 &&
                                byte_data == 8'd5
                            ) ||
                            (
                                command_reg == 8'h02 &&
                                byte_data == 8'd1
                            ) ||
                            (
                                command_reg == 8'h10 &&
                                byte_data == 8'd20
                            )
                        ) begin

                            length_reg <= byte_data;
                            checksum <= checksum ^ byte_data;
                            byte_count <= 0;

                            state <= PAYLOAD;

                        end else begin

                            packet_error <= 1'b1;
                            state <= IDLE;

                        end

                    end

                    // ----------------------------------------
                    // PAYLOAD
                    // ----------------------------------------

                    PAYLOAD: begin

                        payload_mem[byte_count] <= byte_data;

                        checksum <= checksum ^ byte_data;

                        if (byte_count == length_reg - 1'b1) begin
                            state <= CHECK;
                        end else begin
                            byte_count <= byte_count + 1'b1;
                        end

                    end

                    // ----------------------------------------
                    // CHECKSUM
                    // ----------------------------------------

                    CHECK: begin

                        if (byte_data == checksum) begin

                            packet_command <= command_reg;
                            packet_length <= length_reg;

                            for (i = 0; i < MAX_PAYLOAD; i = i + 1)
                                packet_payload[i*8 +: 8] <=
                                    payload_mem[i];

                            packet_valid <= 1'b1;

                        end else begin

                            packet_error <= 1'b1;

                        end

                        state <= IDLE;

                    end

                    default: begin
                        state <= IDLE;
                    end

                endcase

            end

        end

    end

endmodule