`timescale 1ns / 1ps

module uart_axi_lite_master (

    input wire clk,
    input wire rst,

    // Packet interface
    input wire [7:0] packet_command,
    input wire [7:0] packet_length,
    input wire [159:0] packet_payload,
    input wire packet_valid,

    // AXI4-Lite master interface
    output reg [7:0] m_axi_awaddr,
    output reg m_axi_awvalid,
    input wire m_axi_awready,

    output reg [31:0] m_axi_wdata,
    output reg [3:0] m_axi_wstrb,
    output reg m_axi_wvalid,
    input wire m_axi_wready,

    input wire [1:0] m_axi_bresp,
    input wire m_axi_bvalid,
    output reg m_axi_bready,

    output reg [7:0] m_axi_araddr,
    output reg m_axi_arvalid,
    input wire m_axi_arready,

    input wire [31:0] m_axi_rdata,
    input wire [1:0] m_axi_rresp,
    input wire m_axi_rvalid,
    output reg m_axi_rready,

    // Transaction response
    output reg response_valid,
    output reg [7:0] response_command,
    output reg [31:0] response_data,
    output reg [1:0] response_code,

    output wire busy,
    output reg command_error

);

    localparam IDLE       = 4'd0;
    localparam WRITE_REQ  = 4'd1;
    localparam WRITE_RESP = 4'd2;
    localparam READ_REQ   = 4'd3;
    localparam READ_RESP  = 4'd4;
    localparam COMPLETE   = 4'd5;

    reg [3:0] state;

    reg aw_done;
    reg w_done;

    reg [7:0] address_reg;
    reg [31:0] data_reg;

    reg [7:0] command_reg;

    assign busy = (state != IDLE);

    always @(posedge clk) begin

        if (rst) begin

            state <= IDLE;

            m_axi_awaddr <= 0;
            m_axi_awvalid <= 0;

            m_axi_wdata <= 0;
            m_axi_wstrb <= 4'b1111;
            m_axi_wvalid <= 0;

            m_axi_bready <= 0;

            m_axi_araddr <= 0;
            m_axi_arvalid <= 0;

            m_axi_rready <= 0;

            aw_done <= 0;
            w_done <= 0;

            address_reg <= 0;
            data_reg <= 0;
            command_reg <= 0;

            response_valid <= 0;
            response_command <= 0;
            response_data <= 0;
            response_code <= 0;

            command_error <= 0;

        end else begin

            response_valid <= 0;

            case (state)

                // ============================================
                // IDLE
                // ============================================

                IDLE: begin

                    m_axi_awvalid <= 0;
                    m_axi_wvalid <= 0;
                    m_axi_bready <= 0;

                    m_axi_arvalid <= 0;
                    m_axi_rready <= 0;

                    aw_done <= 0;
                    w_done <= 0;

                    

                    if (packet_valid) begin

                        command_error <= 1'b0;

                        command_reg <= packet_command;

                        address_reg <= packet_payload[7:0];

                        if (
                            packet_command == 8'h01 &&
                            packet_length == 8'd5
                        ) begin

                            data_reg <= {
                                packet_payload[39:32],
                                packet_payload[31:24],
                                packet_payload[23:16],
                                packet_payload[15:8]
                            };

                            m_axi_awaddr <= packet_payload[7:0];
                            m_axi_awvalid <= 1;

                            m_axi_wdata <= {
                                packet_payload[39:32],
                                packet_payload[31:24],
                                packet_payload[23:16],
                                packet_payload[15:8]
                            };

                            m_axi_wstrb <= 4'b1111;
                            m_axi_wvalid <= 1;

                            state <= WRITE_REQ;

                        end else if (
                            packet_command == 8'h02 &&
                            packet_length == 8'd1
                        ) begin

                            m_axi_araddr <= packet_payload[7:0];
                            m_axi_arvalid <= 1;

                            state <= READ_REQ;

                        end else begin

                            command_error <= 1;
                            response_command <= packet_command;
                            response_data <= 0;
                            response_code <= 2'b10;
                            response_valid <= 1;

                        end

                    end

                end

                // ============================================
                // WRITE REQUEST
                // ============================================

                WRITE_REQ: begin

                    if (m_axi_awvalid && m_axi_awready) begin
                        m_axi_awvalid <= 0;
                        aw_done <= 1;
                    end

                    if (m_axi_wvalid && m_axi_wready) begin
                        m_axi_wvalid <= 0;
                        w_done <= 1;
                    end

                    if (
                        (aw_done || (m_axi_awvalid && m_axi_awready)) &&
                        (w_done || (m_axi_wvalid && m_axi_wready))
                    ) begin

                        m_axi_bready <= 1;
                        state <= WRITE_RESP;

                    end

                end

                // ============================================
                // WRITE RESPONSE
                // ============================================

                WRITE_RESP: begin

                    if (m_axi_bvalid && m_axi_bready) begin

                        m_axi_bready <= 0;

                        response_command <= command_reg;
                        response_data <= 0;
                        response_code <= m_axi_bresp;

                        if (m_axi_bresp != 2'b00)
                            command_error <= 1;

                        response_valid <= 1;

                        state <= IDLE;

                    end

                end

                // ============================================
                // READ ADDRESS
                // ============================================

                READ_REQ: begin

                    if (m_axi_arvalid && m_axi_arready) begin

                        m_axi_arvalid <= 0;
                        m_axi_rready <= 1;

                        state <= READ_RESP;

                    end

                end

                // ============================================
                // READ RESPONSE
                // ============================================

                READ_RESP: begin

                    if (m_axi_rvalid && m_axi_rready) begin

                        m_axi_rready <= 0;

                        response_command <= command_reg;
                        response_data <= m_axi_rdata;
                        response_code <= m_axi_rresp;

                        if (m_axi_rresp != 2'b00)
                            command_error <= 1;

                        response_valid <= 1;

                        state <= IDLE;

                    end

                end

                default: begin
                    state <= IDLE;
                end

            endcase

        end

    end

endmodule