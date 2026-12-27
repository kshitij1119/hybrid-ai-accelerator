`timescale 1ns / 1ps

module uart_accelerator_host #(
    parameter integer CLKS_PER_BIT = 868
)(
    input wire clk,
    input wire rst,

    // UART physical interface
    input wire uart_rx_pin,

    // AXI4-Lite master interface
    output wire [7:0] m_axi_awaddr,
    output wire m_axi_awvalid,
    input wire m_axi_awready,

    output wire [31:0] m_axi_wdata,
    output wire [3:0] m_axi_wstrb,
    output wire m_axi_wvalid,
    input wire m_axi_wready,

    input wire [1:0] m_axi_bresp,
    input wire m_axi_bvalid,
    output wire m_axi_bready,

    output wire [7:0] m_axi_araddr,
    output wire m_axi_arvalid,
    input wire m_axi_arready,

    input wire [31:0] m_axi_rdata,
    input wire [1:0] m_axi_rresp,
    input wire m_axi_rvalid,
    output wire m_axi_rready,

    // AXI4-Stream master interface
    output wire [31:0] m_axis_tdata,
    output wire m_axis_tvalid,
    input wire m_axis_tready,
    output wire m_axis_tlast,

    // Accelerator job control
    output reg job_start,
    output reg [7:0] k_tiles_total,

    // Status
    output wire lite_busy,
    output wire stream_busy,
    output wire stream_done,
    output wire host_error,
    output wire unsupported_command
);

    // ========================================================
    // UART RECEIVER
    // ========================================================

    wire [7:0] uart_byte;
    wire uart_byte_valid;

    uart_rx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) uart_receiver (
        .clk(clk),
        .rst(rst),
        .rx(uart_rx_pin),
        .data_out(uart_byte),
        .data_valid(uart_byte_valid)
    );

    // ========================================================
    // PACKET RECEIVER
    // ========================================================

    wire [7:0] packet_command;
    wire [7:0] packet_length;
    wire [159:0] packet_payload;
    wire packet_valid;
    wire packet_error;

    uart_packet_rx #(
        .MAX_PAYLOAD(20)
    ) packet_receiver (
        .clk(clk),
        .rst(rst),

        .byte_data(uart_byte),
        .byte_valid(uart_byte_valid),

        .packet_command(packet_command),
        .packet_length(packet_length),
        .packet_payload(packet_payload),

        .packet_valid(packet_valid),
        .packet_error(packet_error)
    );

    // ========================================================
    // PACKET DISPATCHER
    // ========================================================

    wire [7:0] lite_packet_command;
    wire [7:0] lite_packet_length;
    wire [159:0] lite_packet_payload;
    wire lite_packet_valid;

    wire [7:0] stream_packet_command;
    wire [7:0] stream_packet_length;
    wire [159:0] stream_packet_payload;
    wire stream_packet_valid;

    uart_packet_dispatcher dispatcher (
        .clk(clk),
        .rst(rst),

        .packet_command(packet_command),
        .packet_length(packet_length),
        .packet_payload(packet_payload),
        .packet_valid(packet_valid),

        .lite_packet_command(lite_packet_command),
        .lite_packet_length(lite_packet_length),
        .lite_packet_payload(lite_packet_payload),
        .lite_packet_valid(lite_packet_valid),

        .stream_packet_command(stream_packet_command),
        .stream_packet_length(stream_packet_length),
        .stream_packet_payload(stream_packet_payload),
        .stream_packet_valid(stream_packet_valid),

        .unsupported_command(unsupported_command)
    );

    // ========================================================
    // AXI4-LITE MASTER
    // ========================================================

    wire lite_response_valid;
    wire [7:0] lite_response_command;
    wire [31:0] lite_response_data;
    wire [1:0] lite_response_code;
    wire lite_command_error;

    uart_axi_lite_master lite_master (
        .clk(clk),
        .rst(rst),

        .packet_command(lite_packet_command),
        .packet_length(lite_packet_length),
        .packet_payload(lite_packet_payload),
        .packet_valid(lite_packet_valid),

        .m_axi_awaddr(m_axi_awaddr),
        .m_axi_awvalid(m_axi_awvalid),
        .m_axi_awready(m_axi_awready),

        .m_axi_wdata(m_axi_wdata),
        .m_axi_wstrb(m_axi_wstrb),
        .m_axi_wvalid(m_axi_wvalid),
        .m_axi_wready(m_axi_wready),

        .m_axi_bresp(m_axi_bresp),
        .m_axi_bvalid(m_axi_bvalid),
        .m_axi_bready(m_axi_bready),

        .m_axi_araddr(m_axi_araddr),
        .m_axi_arvalid(m_axi_arvalid),
        .m_axi_arready(m_axi_arready),

        .m_axi_rdata(m_axi_rdata),
        .m_axi_rresp(m_axi_rresp),
        .m_axi_rvalid(m_axi_rvalid),
        .m_axi_rready(m_axi_rready),

        .response_valid(lite_response_valid),
        .response_command(lite_response_command),
        .response_data(lite_response_data),
        .response_code(lite_response_code),

        .busy(lite_busy),
        .command_error(lite_command_error)
    );

    // ========================================================
    // AXI4-STREAM MASTER
    // ========================================================

    wire stream_command_error;

    uart_axi_stream_master stream_master (
        .clk(clk),
        .rst(rst),

        .job_start(job_start),
        .k_tiles_total(k_tiles_total),

        .busy(stream_busy),
        .done(stream_done),
        .command_error(stream_command_error),

        .packet_command(stream_packet_command),
        .packet_length(stream_packet_length),
        .packet_payload(stream_packet_payload),
        .packet_valid(stream_packet_valid),

        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast(m_axis_tlast)
    );

    // ========================================================
    // REGISTER WRITE TRACKING
    // ========================================================

    localparam REG_CONTROL = 8'h00;
    localparam REG_K_TILES = 8'h10;

    reg pending_write;
    reg pending_ktiles_write;
    reg pending_start;

    reg [7:0] pending_address;
    reg [31:0] pending_data;

    // ========================================================
    // JOB CONFIGURATION AND START CONTROL
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            job_start <= 1'b0;

            k_tiles_total <= 0;

            pending_write <= 0;
            pending_ktiles_write <= 0;
            pending_start <= 0;

            pending_address <= 0;
            pending_data <= 0;

        end

        else begin

            // Default: one-cycle start pulse.

            job_start <= 1'b0;

            // Capture an accepted AXI-Lite write packet.

            if (lite_packet_valid &&
                !lite_busy &&
                !pending_write) begin

                if (lite_packet_command == 8'h01) begin

                    pending_write <= 1'b1;

                    pending_address <= lite_packet_payload[7:0];

                    pending_data <= {
                        lite_packet_payload[39:32],
                        lite_packet_payload[31:24],
                        lite_packet_payload[23:16],
                        lite_packet_payload[15:8]
                    };

                    pending_ktiles_write <=
                        (lite_packet_payload[7:0] == REG_K_TILES);

                    pending_start <=
                        (lite_packet_payload[7:0] == REG_CONTROL) &&
                        lite_packet_payload[8];

                end

            end

            // Process completed AXI-Lite write.

            if (lite_response_valid &&
                lite_response_command == 8'h01 &&
                pending_write) begin

                if (lite_response_code == 2'b00) begin

                    if (pending_ktiles_write)
                        k_tiles_total <= pending_data[7:0];

                    if (pending_start && k_tiles_total != 0)
                        job_start <= 1'b1;

                end

                pending_write <= 1'b0;
                pending_ktiles_write <= 1'b0;
                pending_start <= 1'b0;

            end

        end

    end

    // ========================================================
    // ERROR AGGREGATION
    // ========================================================

    assign host_error =
        packet_error |
        unsupported_command |
        lite_command_error |
        stream_command_error;

endmodule