`timescale 1ns / 1ps

module accelerator_axi_lite_ctrl_tb;

    // ============================================================
    // CLOCK AND RESET
    // ============================================================

    reg clk;
    reg resetn;

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    // ============================================================
    // AXI4-LITE SIGNALS
    // ============================================================

    reg  [7:0]  awaddr;
    reg         awvalid;
    wire        awready;

    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    reg         wvalid;
    wire        wready;

    wire [1:0]  bresp;
    wire        bvalid;
    reg         bready;

    reg  [7:0]  araddr;
    reg         arvalid;
    wire        arready;

    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;
    reg         rready;

    // ============================================================
    // ACCELERATOR STATUS INPUTS
    // ============================================================

    reg accel_busy;
    reg accel_done;
    reg accel_error;
    reg accel_result_valid;

    // ============================================================
    // ACCELERATOR CONFIGURATION OUTPUTS
    // ============================================================

    wire         start_pulse;
    wire         acc_bank;
    wire [3:0]   acc_base_addr;
    wire [7:0]   k_tiles_total;

    wire [127:0] bias_config;
    wire [127:0] multiplier_config;

    wire [23:0]  shift_config;
    wire [3:0]   relu_config;

    // ============================================================
    // TEST COUNTERS
    // ============================================================

    integer passed;
    integer failed;
    integer start_count;

    // ============================================================
    // DUT
    // ============================================================

    accelerator_axi_lite_ctrl #(
        .ADDR_WIDTH(8),
        .DATA_WIDTH(32)
    ) dut (
        .s_axi_aclk(clk),
        .s_axi_aresetn(resetn),

        .s_axi_awaddr(awaddr),
        .s_axi_awvalid(awvalid),
        .s_axi_awready(awready),

        .s_axi_wdata(wdata),
        .s_axi_wstrb(wstrb),
        .s_axi_wvalid(wvalid),
        .s_axi_wready(wready),

        .s_axi_bresp(bresp),
        .s_axi_bvalid(bvalid),
        .s_axi_bready(bready),

        .s_axi_araddr(araddr),
        .s_axi_arvalid(arvalid),
        .s_axi_arready(arready),

        .s_axi_rdata(rdata),
        .s_axi_rresp(rresp),
        .s_axi_rvalid(rvalid),
        .s_axi_rready(rready),

        .accel_busy(accel_busy),
        .accel_done(accel_done),
        .accel_error(accel_error),
        .accel_result_valid(accel_result_valid),

        .start_pulse(start_pulse),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .bias_config(bias_config),
        .multiplier_config(multiplier_config),
        .shift_config(shift_config),
        .relu_config(relu_config)
    );

    // ============================================================
    // START PULSE MONITOR
    // ============================================================

    always @(posedge clk) begin
        if (!resetn)
            start_count <= 0;
        else if (start_pulse)
            start_count <= start_count + 1;
    end

    // ============================================================
    // AXI WRITE TASK
    //
    // order = 0: AW channel first
    // order = 1: W channel first
    //
    // Normal writes -> OKAY (00)
    // Invalid writes -> SLVERR (10)
    // ============================================================

    task axi_write;

        input [7:0]  address;
        input [31:0] data;
        input [3:0]  strobe;
        input        order;

        reg [1:0] expected_response;

        begin

            expected_response =
                (address == 8'h50) ? 2'b10 : 2'b00;

            if (order == 1'b0) begin

                // ADDRESS FIRST

                @(negedge clk);

                awaddr  = address;
                awvalid = 1'b1;

                while (awready !== 1'b1)
                    @(negedge clk);

                @(posedge clk);

                @(negedge clk);
                awvalid = 1'b0;

                // DATA CHANNEL

                wdata  = data;
                wstrb  = strobe;
                wvalid = 1'b1;

                while (wready !== 1'b1)
                    @(negedge clk);

                @(posedge clk);

                @(negedge clk);
                wvalid = 1'b0;

            end
            else begin

                // DATA FIRST

                @(negedge clk);

                wdata  = data;
                wstrb  = strobe;
                wvalid = 1'b1;

                while (wready !== 1'b1)
                    @(negedge clk);

                @(posedge clk);

                @(negedge clk);
                wvalid = 1'b0;

                // ADDRESS CHANNEL

                awaddr  = address;
                awvalid = 1'b1;

                while (awready !== 1'b1)
                    @(negedge clk);

                @(posedge clk);

                @(negedge clk);
                awvalid = 1'b0;

            end

            // WRITE RESPONSE

            while (bvalid !== 1'b1)
                @(negedge clk);

            if (bresp === expected_response) begin

                passed = passed + 1;

                $display(
                    "PASS: WRITE [%02h] RESPONSE = %b",
                    address,
                    bresp
                );

            end
            else begin

                failed = failed + 1;

                $display(
                    "FAIL: WRITE [%02h] expected=%b actual=%b",
                    address,
                    expected_response,
                    bresp
                );

            end

            bready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            bready = 1'b0;

        end

    endtask

    // ============================================================
    // AXI READ TASK
    // ============================================================

    task axi_read;

        input [7:0]  address;
        input [31:0] expected_data;
        input [1:0]  expected_response;

        reg [31:0] actual_data;
        reg [1:0]  actual_response;

        begin

            @(negedge clk);

            araddr  = address;
            arvalid = 1'b1;

            while (arready !== 1'b1)
                @(negedge clk);

            @(posedge clk);

            @(negedge clk);
            arvalid = 1'b0;

            while (rvalid !== 1'b1)
                @(negedge clk);

            actual_data     = rdata;
            actual_response = rresp;

            if ((actual_data === expected_data) &&
                (actual_response === expected_response)) begin

                passed = passed + 1;

                $display(
                    "PASS: READ [%02h] = %08h",
                    address,
                    actual_data
                );

            end
            else begin

                failed = failed + 1;

                $display(
                    "FAIL: READ [%02h] expected=%08h actual=%08h response=%b",
                    address,
                    expected_data,
                    actual_data,
                    actual_response
                );

            end

            rready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            rready = 1'b0;

        end

    endtask

    // ============================================================
    // WRITE RESPONSE BACKPRESSURE TEST
    // ============================================================

    task test_write_backpressure;

        integer i;
        reg stable;

        begin

            $display("");
            $display("TEST: Write response backpressure");

            // Send a normal write.

            @(negedge clk);

            awaddr  = 8'h08;
            awvalid = 1'b1;

            while (awready !== 1'b1)
                @(negedge clk);

            @(posedge clk);

            @(negedge clk);
            awvalid = 1'b0;

            wdata  = 32'h00000001;
            wstrb  = 4'hF;
            wvalid = 1'b1;

            while (wready !== 1'b1)
                @(negedge clk);

            @(posedge clk);

            @(negedge clk);
            wvalid = 1'b0;

            // Wait for response.

            while (bvalid !== 1'b1)
                @(negedge clk);

            // Keep BREADY low.

            bready = 1'b0;
            stable = 1'b1;

            repeat (4) begin

                @(posedge clk);

                if (bvalid !== 1'b1 ||
                    bresp !== 2'b00)
                    stable = 1'b0;

            end

            if (stable) begin

                passed = passed + 1;

                $display(
                    "PASS: Write response held during backpressure"
                );

            end
            else begin

                failed = failed + 1;

                $display(
                    "FAIL: Write response was not held"
                );

            end

            // Accept response.

            @(negedge clk);
            bready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            bready = 1'b0;

        end

    endtask

    // ============================================================
    // READ RESPONSE BACKPRESSURE TEST
    // ============================================================

    task test_read_backpressure;

        reg [31:0] saved_data;
        reg stable;

        begin

            $display("");
            $display("TEST: Read response backpressure");

            @(negedge clk);

            araddr  = 8'h08;
            arvalid = 1'b1;

            while (arready !== 1'b1)
                @(negedge clk);

            @(posedge clk);

            @(negedge clk);
            arvalid = 1'b0;

            while (rvalid !== 1'b1)
                @(negedge clk);

            saved_data = rdata;

            // Keep RREADY low.

            rready = 1'b0;
            stable = 1'b1;

            repeat (4) begin

                @(posedge clk);

                if (rvalid !== 1'b1 ||
                    rdata !== saved_data ||
                    rresp !== 2'b00)
                    stable = 1'b0;

            end

            if (stable) begin

                passed = passed + 1;

                $display(
                    "PASS: Read response held during backpressure"
                );

            end
            else begin

                failed = failed + 1;

                $display(
                    "FAIL: Read response was not held"
                );

            end

            // Accept response.

            @(negedge clk);
            rready = 1'b1;

            @(posedge clk);

            @(negedge clk);
            rready = 1'b0;

        end

    endtask

    // ============================================================
    // MAIN TEST SEQUENCE
    // ============================================================

    initial begin

        $dumpfile("build/implementation/axi_lite.vcd");
        $dumpvars(0, accelerator_axi_lite_ctrl_tb);

        // Initialize counters.

        passed      = 0;
        failed      = 0;
        start_count = 0;

        // Initialize AXI signals.

        awaddr  = 0;
        awvalid = 0;

        wdata   = 0;
        wstrb   = 0;
        wvalid  = 0;

        bready  = 0;

        araddr  = 0;
        arvalid = 0;
        rready  = 0;

        // Initialize accelerator status.

        accel_busy         = 0;
        accel_done         = 0;
        accel_error        = 0;
        accel_result_valid = 0;

        // Reset.

        resetn = 0;

        repeat (5) @(posedge clk);

        @(negedge clk);
        resetn = 1;

        repeat (3) @(posedge clk);

        $display("");
        $display("======================================");
        $display("AXI4-LITE CONTROL REGISTER TEST");
        $display("======================================");

        // ========================================================
        // TEST 1: CONFIGURATION REGISTERS
        // ========================================================

        $display("");
        $display("TEST 1: Configuration writes");

        axi_write(8'h08, 32'h00000001, 4'hF, 0);
        axi_write(8'h0C, 32'h00000005, 4'hF, 1);
        axi_write(8'h10, 32'h00000010, 4'hF, 0);

        axi_read(8'h08, 32'h00000001, 2'b00);
        axi_read(8'h0C, 32'h00000005, 2'b00);
        axi_read(8'h10, 32'h00000010, 2'b00);

        // ========================================================
        // TEST 2: BIAS CONFIGURATION
        // ========================================================

        $display("");
        $display("TEST 2: Bias configuration");

        axi_write(8'h20, 32'h11111111, 4'hF, 0);
        axi_write(8'h24, 32'h22222222, 4'hF, 1);
        axi_write(8'h28, 32'h33333333, 4'hF, 0);
        axi_write(8'h2C, 32'h44444444, 4'hF, 1);

        axi_read(8'h20, 32'h11111111, 2'b00);
        axi_read(8'h24, 32'h22222222, 2'b00);
        axi_read(8'h28, 32'h33333333, 2'b00);
        axi_read(8'h2C, 32'h44444444, 2'b00);

        // ========================================================
        // TEST 3: MULTIPLIER CONFIGURATION
        // ========================================================

        $display("");
        $display("TEST 3: Multiplier configuration");

        axi_write(8'h30, 32'hAAAAAAAA, 4'hF, 0);
        axi_write(8'h34, 32'hBBBBBBBB, 4'hF, 1);
        axi_write(8'h38, 32'hCCCCCCCC, 4'hF, 0);
        axi_write(8'h3C, 32'hDDDDDDDD, 4'hF, 1);

        axi_read(8'h30, 32'hAAAAAAAA, 2'b00);
        axi_read(8'h34, 32'hBBBBBBBB, 2'b00);
        axi_read(8'h38, 32'hCCCCCCCC, 2'b00);
        axi_read(8'h3C, 32'hDDDDDDDD, 2'b00);

        // ========================================================
        // TEST 4: BYTE STROBES
        // ========================================================

        $display("");
        $display("TEST 4: Byte strobes");

        // Previously stored value: 11111111
        // Update byte 0 to AA.
        // Expected: 111111AA.

        axi_write(8'h20, 32'h000000AA, 4'b0001, 0);

        axi_read(8'h20, 32'h111111AA, 2'b00);

        // ========================================================
        // TEST 5: QUANTIZATION CONFIGURATION
        // ========================================================

        $display("");
        $display("TEST 5: Quantization configuration");

        // Shift = 0x123456
        // ReLU = 0xB

        axi_write(8'h40, 32'h0B123456, 4'b1111, 1);

        axi_read(8'h40, 32'h0B123456, 2'b00);

        // ========================================================
        // TEST 5B: INDEPENDENT QUANTIZATION BYTE STROBES
        // ========================================================

        $display("");
        $display("TEST 5B: Independent quantization byte strobes");

        // Update byte 0.

        axi_write(8'h40, 32'h000000AA, 4'b0001, 0);
        axi_read(8'h40, 32'h0B1234AA, 2'b00);

        // Update byte 1.

        axi_write(8'h40, 32'h0000BB00, 4'b0010, 1);
        axi_read(8'h40, 32'h0B12BBAA, 2'b00);

        // Update byte 2.

        axi_write(8'h40, 32'h00CC0000, 4'b0100, 0);
        axi_read(8'h40, 32'h0BCCBBAA, 2'b00);

        // Update byte 3: ReLU field.

        axi_write(8'h40, 32'h05000000, 4'b1000, 1);
        axi_read(8'h40, 32'h05CCBBAA, 2'b00);

        // ========================================================
        // TEST 6: ACCELERATOR STATUS
        // ========================================================

        $display("");
        $display("TEST 6: Accelerator status");

        accel_busy         = 1'b1;
        accel_done         = 1'b1;
        accel_error        = 1'b0;
        accel_result_valid = 1'b1;

        // Status:
        // bit 0 = busy
        // bit 1 = done
        // bit 2 = error
        // bit 3 = result_valid
        //
        // Expected = 0x0B.

        axi_read(8'h04, 32'h0000000B, 2'b00);

        // ========================================================
        // TEST 7: START COMMAND
        // ========================================================

        $display("");
        $display("TEST 7: Start command");

        accel_busy = 1'b0;
        accel_done = 1'b0;

        repeat (2) @(posedge clk);

        axi_write(8'h00, 32'h00000001, 4'hF, 0);

        repeat (3) @(posedge clk);

        if (start_count == 1) begin

            passed = passed + 1;

            $display(
                "PASS: Start pulse generated exactly once"
            );

        end
        else begin

            failed = failed + 1;

            $display(
                "FAIL: Expected one start pulse, got %0d",
                start_count
            );

        end

        // ========================================================
        // TEST 8: INVALID ADDRESS
        // ========================================================

        $display("");
        $display("TEST 8: Invalid address");

        axi_write(8'h50, 32'h12345678, 4'hF, 1);

        axi_read(
            8'h50,
            32'h00000000,
            2'b10
        );

        // ========================================================
        // TEST 9: WRITE RESPONSE BACKPRESSURE
        // ========================================================

        test_write_backpressure();

        // ========================================================
        // TEST 10: READ RESPONSE BACKPRESSURE
        // ========================================================

        test_read_backpressure();

        // ========================================================
        // FINAL SUMMARY
        // ========================================================

        repeat (5) @(posedge clk);

        $display("");
        $display("======================================");
        $display("AXI4-LITE VERIFICATION SUMMARY");
        $display("======================================");

        $display("Passed: %0d", passed);
        $display("Failed: %0d", failed);

        if (failed == 0) begin

            $display(
                "RESULT: ALL AXI4-LITE TESTS PASSED"
            );

        end
        else begin

            $display(
                "RESULT: AXI4-LITE TESTS FAILED"
            );

        end

        $display("======================================");

        $finish;

    end

endmodule