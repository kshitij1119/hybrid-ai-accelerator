`timescale 1ns / 1ps

module accelerator_axi_top (

    input wire clk,
    input wire rst,

    // ========================================================
    // AXI4-LITE CONTROL INTERFACE
    // ========================================================

    input wire [7:0] s_axi_awaddr,
    input wire s_axi_awvalid,
    output wire s_axi_awready,

    input wire [31:0] s_axi_wdata,
    input wire [3:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,

    output wire [1:0] s_axi_bresp,
    output wire s_axi_bvalid,
    input wire s_axi_bready,

    input wire [7:0] s_axi_araddr,
    input wire s_axi_arvalid,
    output wire s_axi_arready,

    output wire [31:0] s_axi_rdata,
    output wire [1:0] s_axi_rresp,
    output wire s_axi_rvalid,
    input wire s_axi_rready,

    // ========================================================
    // AXI4-STREAM INPUT
    // ========================================================

    input wire [31:0] s_axis_tdata,
    input wire s_axis_tvalid,
    output wire s_axis_tready,
    input wire s_axis_tlast,

    // ========================================================
    // AXI4-STREAM OUTPUT
    // ========================================================

    output wire [31:0] m_axis_tdata,
    output wire m_axis_tvalid,
    input wire m_axis_tready,
    output wire m_axis_tlast,
    output wire [3:0] m_axis_tkeep,

    // ========================================================
    // STATUS
    // ========================================================

    output wire busy,
    output wire done,
    output wire error

);

    // ========================================================
    // INTERNAL CONTROL SIGNALS
    // ========================================================

    wire start_pulse;

    wire acc_bank;
    wire [3:0] acc_base_addr;
    wire [7:0] k_tiles_total;

    wire [127:0] bias_config;
    wire [127:0] multiplier_config;

    wire [23:0] shift_config;
    wire [3:0] relu_config;

    // ========================================================
    // STREAM BRIDGE SIGNALS
    // ========================================================

    wire tile_valid;
    wire tile_ready;

    wire [127:0] tile_weights;
    wire [31:0] tile_activation;

    wire input_done;

    wire stream_error;
    wire output_error;

    // ========================================================
    // ACCELERATOR SIGNALS
    // ========================================================

    wire core_busy;
    wire core_done;
    wire core_result_valid;
    wire core_error;

    wire [127:0] accumulator_results;
    wire [31:0] simd_results;

    // ========================================================
    // AXI4-LITE CONTROL REGISTER MODULE
    // ========================================================

    accelerator_axi_lite_ctrl #(
        .ADDR_WIDTH(8),
        .DATA_WIDTH(32)
    ) control_unit (

        .s_axi_aclk(clk),
        .s_axi_aresetn(~rst),

        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),

        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),

        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),

        .s_axi_araddr(s_axi_araddr),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),

        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),

        .accel_busy(core_busy),
        .accel_done(core_done),
        .accel_error(core_error | stream_error | output_error),
        .accel_result_valid(core_result_valid),

        .start_pulse(start_pulse),

        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .bias_config(bias_config),
        .multiplier_config(multiplier_config),

        .shift_config(shift_config),
        .relu_config(relu_config)

    );

    // ========================================================
    // AXI4-STREAM INPUT/OUTPUT BRIDGE
    // ========================================================

    accelerator_axis_stream_bridge stream_bridge (

        .clk(clk),
        .rst(rst),

        .start(start_pulse),
        .k_tiles_total(k_tiles_total),

        .s_axis_tdata(s_axis_tdata),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast(s_axis_tlast),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),

        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .input_done(input_done),

        .core_result_valid(core_result_valid),
        .core_result_data(simd_results),

        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),

        .m_axis_tlast(m_axis_tlast),
        .m_axis_tkeep(m_axis_tkeep),

        .stream_error(stream_error),
        .output_error(output_error)

    );

    // ========================================================
    // EXISTING VERIFIED ACCELERATOR
    // ========================================================

    accelerator_streaming_simd_top compute_core (

        .clk(clk),
        .rst(rst),

        .start(start_pulse),

        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),

        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .bias_in(bias_config),
        .multiplier_in(multiplier_config),

        .shift_in(shift_config),
        .relu_enable(relu_config),

        .busy(core_busy),
        .done(core_done),
        .result_valid(core_result_valid),
        .error(core_error),

        .accumulator_results(accumulator_results),
        .simd_results(simd_results)

    );

    // ========================================================
    // EXTERNAL STATUS
    // ========================================================

    assign busy = core_busy;

    assign done = core_done;

    assign error =
        core_error |
        stream_error |
        output_error;

endmodule