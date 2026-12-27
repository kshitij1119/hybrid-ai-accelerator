`timescale 1ns / 1ps

module accelerator_axi_lite_ctrl #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
)(
    input wire s_axi_aclk,
    input wire s_axi_aresetn,

    // AXI4-Lite Write Address
    input wire [ADDR_WIDTH-1:0] s_axi_awaddr,
    input wire s_axi_awvalid,
    output wire s_axi_awready,

    // AXI4-Lite Write Data
    input wire [DATA_WIDTH-1:0] s_axi_wdata,
    input wire [DATA_WIDTH/8-1:0] s_axi_wstrb,
    input wire s_axi_wvalid,
    output wire s_axi_wready,

    // AXI4-Lite Write Response
    output reg [1:0] s_axi_bresp,
    output reg s_axi_bvalid,
    input wire s_axi_bready,

    // AXI4-Lite Read Address
    input wire [ADDR_WIDTH-1:0] s_axi_araddr,
    input wire s_axi_arvalid,
    output wire s_axi_arready,

    // AXI4-Lite Read Data
    output reg [DATA_WIDTH-1:0] s_axi_rdata,
    output reg [1:0] s_axi_rresp,
    output reg s_axi_rvalid,
    input wire s_axi_rready,

    // Accelerator Status
    input wire accel_busy,
    input wire accel_done,
    input wire accel_error,
    input wire accel_result_valid,

    // Accelerator Configuration
    output reg start_pulse,
    output reg acc_bank,
    output reg [3:0] acc_base_addr,
    output reg [7:0] k_tiles_total,

    output reg [127:0] bias_config,
    output reg [127:0] multiplier_config,

    output reg [23:0] shift_config,
    output reg [3:0] relu_config
);

    // ============================================================
    // REGISTER MAP
    // ============================================================

    localparam ADDR_CONTROL      = 8'h00;
    localparam ADDR_STATUS       = 8'h04;
    localparam ADDR_ACC_BANK     = 8'h08;
    localparam ADDR_ACC_BASE     = 8'h0C;
    localparam ADDR_K_TILES      = 8'h10;

    localparam ADDR_BIAS0        = 8'h20;
    localparam ADDR_BIAS1        = 8'h24;
    localparam ADDR_BIAS2        = 8'h28;
    localparam ADDR_BIAS3        = 8'h2C;

    localparam ADDR_MULT0        = 8'h30;
    localparam ADDR_MULT1        = 8'h34;
    localparam ADDR_MULT2        = 8'h38;
    localparam ADDR_MULT3        = 8'h3C;

    localparam ADDR_QUANT_CONFIG = 8'h40;

    localparam RESP_OKAY         = 2'b00;
    localparam RESP_SLVERR       = 2'b10;

    // ============================================================
    // WRITE CHANNEL STORAGE
    // ============================================================

    reg [ADDR_WIDTH-1:0] awaddr_reg;
    reg [DATA_WIDTH-1:0] wdata_reg;
    reg [DATA_WIDTH/8-1:0] wstrb_reg;

    reg aw_hold;
    reg w_hold;

    assign s_axi_awready = !aw_hold && !s_axi_bvalid;
    assign s_axi_wready  = !w_hold  && !s_axi_bvalid;

    // ============================================================
    // READ CHANNEL
    // ============================================================

    assign s_axi_arready = !s_axi_rvalid;

    // ============================================================
    // WRITE ADDRESS AND DATA CAPTURE
    // ============================================================

    always @(posedge s_axi_aclk) begin

        if (!s_axi_aresetn) begin

            awaddr_reg <= {ADDR_WIDTH{1'b0}};
            wdata_reg  <= {DATA_WIDTH{1'b0}};
            wstrb_reg  <= {(DATA_WIDTH/8){1'b0}};

            aw_hold <= 1'b0;
            w_hold  <= 1'b0;

        end
        else begin

            if (s_axi_awvalid && s_axi_awready) begin
                awaddr_reg <= s_axi_awaddr;
                aw_hold <= 1'b1;
            end

            if (s_axi_wvalid && s_axi_wready) begin
                wdata_reg <= s_axi_wdata;
                wstrb_reg <= s_axi_wstrb;
                w_hold <= 1'b1;
            end

            if (aw_hold && w_hold && !s_axi_bvalid) begin
                aw_hold <= 1'b0;
                w_hold <= 1'b0;
            end

        end

    end

    // ============================================================
    // WRITE RESPONSE AND REGISTER UPDATE
    // ============================================================

    integer i;

    always @(posedge s_axi_aclk) begin

        if (!s_axi_aresetn) begin

            s_axi_bresp <= RESP_OKAY;
            s_axi_bvalid <= 1'b0;

            start_pulse <= 1'b0;

            acc_bank <= 1'b0;
            acc_base_addr <= 4'd0;
            k_tiles_total <= 8'd0;

            bias_config <= 128'd0;
            multiplier_config <= 128'd0;

            shift_config <= 24'd0;
            relu_config <= 4'd0;

        end
        else begin

            // Default: start is a one-cycle pulse.
            start_pulse <= 1'b0;

            // Complete an outstanding response.
            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            // Process a write only after both channels
            // have been independently captured.
            else if (aw_hold && w_hold && !s_axi_bvalid) begin

                s_axi_bvalid <= 1'b1;
                s_axi_bresp <= RESP_OKAY;

                case (awaddr_reg)

                    // ----------------------------------------
                    // CONTROL
                    // ----------------------------------------

                    ADDR_CONTROL: begin

                        if (wstrb_reg[0] && wdata_reg[0])
                            start_pulse <= 1'b1;

                    end

                    // ----------------------------------------
                    // STATUS IS READ ONLY
                    // ----------------------------------------

                    ADDR_STATUS: begin
                        s_axi_bresp <= RESP_SLVERR;
                    end

                    // ----------------------------------------
                    // ACCUMULATOR BANK
                    // ----------------------------------------

                    ADDR_ACC_BANK: begin

                        if (wstrb_reg[0])
                            acc_bank <= wdata_reg[0];

                    end

                    // ----------------------------------------
                    // ACCUMULATOR BASE ADDRESS
                    // ----------------------------------------

                    ADDR_ACC_BASE: begin

                        if (wstrb_reg[0])
                            acc_base_addr <= wdata_reg[3:0];

                    end

                    // ----------------------------------------
                    // NUMBER OF K TILES
                    // ----------------------------------------

                    ADDR_K_TILES: begin

                        if (wstrb_reg[0])
                            k_tiles_total <= wdata_reg[7:0];

                    end

                    // ----------------------------------------
                    // BIAS CONFIGURATION
                    // ----------------------------------------

                    ADDR_BIAS0,
                    ADDR_BIAS1,
                    ADDR_BIAS2,
                    ADDR_BIAS3: begin

                        for (i = 0; i < 4; i = i + 1) begin

                            if (wstrb_reg[i]) begin

                                bias_config[
                                    ((awaddr_reg - ADDR_BIAS0) * 8)
                                    + (i * 8)
                                    +: 8
                                ] <= wdata_reg[i*8 +: 8];

                            end

                        end

                    end

                    // ----------------------------------------
                    // MULTIPLIER CONFIGURATION
                    // ----------------------------------------

                    ADDR_MULT0,
                    ADDR_MULT1,
                    ADDR_MULT2,
                    ADDR_MULT3: begin

                        for (i = 0; i < 4; i = i + 1) begin

                            if (wstrb_reg[i]) begin

                                multiplier_config[
                                    ((awaddr_reg - ADDR_MULT0) * 8)
                                    + (i * 8)
                                    +: 8
                                ] <= wdata_reg[i*8 +: 8];

                            end

                        end

                    end

                    // ----------------------------------------
                    // QUANTIZATION CONFIGURATION
                    //
                    // Byte 0: shift [7:0]
                    // Byte 1: shift [15:8]
                    // Byte 2: shift [23:16]
                    // Byte 3: ReLU [27:24]
                    // ----------------------------------------

                    ADDR_QUANT_CONFIG: begin

                        if (wstrb_reg[0])
                            shift_config[7:0] <= wdata_reg[7:0];

                        if (wstrb_reg[1])
                            shift_config[15:8] <= wdata_reg[15:8];

                        if (wstrb_reg[2])
                            shift_config[23:16] <= wdata_reg[23:16];

                        if (wstrb_reg[3])
                            relu_config <= wdata_reg[27:24];

                    end

                    // ----------------------------------------
                    // INVALID ADDRESS
                    // ----------------------------------------

                    default: begin
                        s_axi_bresp <= RESP_SLVERR;
                    end

                endcase

            end

        end

    end

    // ============================================================
    // READ CHANNEL
    // ============================================================

    always @(posedge s_axi_aclk) begin

        if (!s_axi_aresetn) begin

            s_axi_rdata <= 32'd0;
            s_axi_rresp <= RESP_OKAY;
            s_axi_rvalid <= 1'b0;

        end
        else begin

            // Complete an outstanding read.
            if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end

            // Accept a new read request.
            else if (s_axi_arvalid && s_axi_arready) begin

                s_axi_rvalid <= 1'b1;
                s_axi_rresp <= RESP_OKAY;
                s_axi_rdata <= 32'd0;

                case (s_axi_araddr)

                    // ----------------------------------------
                    // CONTROL
                    // ----------------------------------------

                    ADDR_CONTROL: begin
                        s_axi_rdata <= 32'd0;
                    end

                    // ----------------------------------------
                    // STATUS
                    // ----------------------------------------

                    ADDR_STATUS: begin

                        s_axi_rdata <= {
                            28'd0,
                            accel_result_valid,
                            accel_error,
                            accel_done,
                            accel_busy
                        };

                    end

                    // ----------------------------------------
                    // CONFIGURATION
                    // ----------------------------------------

                    ADDR_ACC_BANK: begin
                        s_axi_rdata <= {31'd0, acc_bank};
                    end

                    ADDR_ACC_BASE: begin
                        s_axi_rdata <= {28'd0, acc_base_addr};
                    end

                    ADDR_K_TILES: begin
                        s_axi_rdata <= {24'd0, k_tiles_total};
                    end

                    // ----------------------------------------
                    // BIAS
                    // ----------------------------------------

                    ADDR_BIAS0: begin
                        s_axi_rdata <= bias_config[31:0];
                    end

                    ADDR_BIAS1: begin
                        s_axi_rdata <= bias_config[63:32];
                    end

                    ADDR_BIAS2: begin
                        s_axi_rdata <= bias_config[95:64];
                    end

                    ADDR_BIAS3: begin
                        s_axi_rdata <= bias_config[127:96];
                    end

                    // ----------------------------------------
                    // MULTIPLIER
                    // ----------------------------------------

                    ADDR_MULT0: begin
                        s_axi_rdata <= multiplier_config[31:0];
                    end

                    ADDR_MULT1: begin
                        s_axi_rdata <= multiplier_config[63:32];
                    end

                    ADDR_MULT2: begin
                        s_axi_rdata <= multiplier_config[95:64];
                    end

                    ADDR_MULT3: begin
                        s_axi_rdata <= multiplier_config[127:96];
                    end

                    // ----------------------------------------
                    // QUANTIZATION
                    // ----------------------------------------

                    ADDR_QUANT_CONFIG: begin

                        s_axi_rdata <= {
                            4'd0,
                            relu_config,
                            shift_config
                        };

                    end

                    // ----------------------------------------
                    // INVALID ADDRESS
                    // ----------------------------------------

                    default: begin
                        s_axi_rdata <= 32'd0;
                        s_axi_rresp <= RESP_SLVERR;
                    end

                endcase

            end

        end

    end

endmodule