`timescale 1ns / 1ps

module accelerator_axis_stream_bridge_tb;

    reg clk;
    reg rst;

    reg start;
    reg [7:0] k_tiles_total;

    reg [31:0] s_axis_tdata;
    reg s_axis_tvalid;
    wire s_axis_tready;
    reg s_axis_tlast;

    wire tile_valid;
    reg tile_ready;

    wire [127:0] tile_weights;
    wire [31:0] tile_activation;

    wire input_done;

    reg core_result_valid;
    reg [31:0] core_result_data;

    wire [31:0] m_axis_tdata;
    wire m_axis_tvalid;
    reg m_axis_tready;

    wire m_axis_tlast;
    wire [3:0] m_axis_tkeep;

    wire stream_error;
    wire output_error;

    integer passed;
    integer failed;

    // ========================================================
    // CLOCK
    // ========================================================

    initial begin

        clk = 0;

        forever #5 clk = ~clk;

    end

    // ========================================================
    // DUT
    // ========================================================

    accelerator_axis_stream_bridge dut (

        .clk(clk),
        .rst(rst),

        .start(start),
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
        .core_result_data(core_result_data),

        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),

        .m_axis_tlast(m_axis_tlast),
        .m_axis_tkeep(m_axis_tkeep),

        .stream_error(stream_error),
        .output_error(output_error)

    );

    // ========================================================
    // AXI INPUT TRANSFER TASK
    // ========================================================

    task send_word;

        input [31:0] data;
        input last;

        begin

            @(negedge clk);

            s_axis_tdata = data;
            s_axis_tlast = last;
            s_axis_tvalid = 1;

            while (s_axis_tready !== 1'b1)
                @(negedge clk);

            @(posedge clk);

            @(negedge clk);

            s_axis_tvalid = 0;
            s_axis_tlast = 0;

        end

    endtask

    // ========================================================
    // TILE CONSUMPTION TASK
    // ========================================================

    task consume_tile;

        input [31:0] expected_activation;
        input [127:0] expected_weights;

        begin

            while (tile_valid !== 1'b1)
                @(negedge clk);

            if (
                tile_activation === expected_activation &&
                tile_weights === expected_weights
            ) begin

                passed = passed + 1;

                $display("PASS: Tile data assembled correctly");

            end

            else begin

                failed = failed + 1;

                $display("FAIL: Tile data mismatch");

                $display("Expected activation: %h", expected_activation);
                $display("Actual activation:   %h", tile_activation);

                $display("Expected weights: %h", expected_weights);
                $display("Actual weights:   %h", tile_weights);

            end

            // Introduce backpressure.

            repeat (3) @(posedge clk);

            @(negedge clk);

            tile_ready = 1;

            @(posedge clk);

            @(negedge clk);

            tile_ready = 0;

        end

    endtask

    // ========================================================
    // MAIN TEST
    // ========================================================

    initial begin

        $dumpfile("build/implementation/axis_stream.vcd");

        $dumpvars(0, accelerator_axis_stream_bridge_tb);

        passed = 0;
        failed = 0;

        rst = 1;

        start = 0;
        k_tiles_total = 0;

        s_axis_tdata = 0;
        s_axis_tvalid = 0;
        s_axis_tlast = 0;

        tile_ready = 0;

        core_result_valid = 0;
        core_result_data = 0;

        m_axis_tready = 0;

        repeat (5) @(posedge clk);

        @(negedge clk);

        rst = 0;

        repeat (2) @(posedge clk);

        $display("");
        $display("======================================");
        $display("AXI4-STREAM BRIDGE VERIFICATION");
        $display("======================================");

        // ====================================================
        // TEST 1: TWO K-TILE INPUT TRANSFERS
        // ====================================================

        $display("");
        $display("TEST 1: Multi-tile input streaming");

        @(negedge clk);

        k_tiles_total = 2;

        start = 1;

        @(posedge clk);

        @(negedge clk);

        start = 0;

        // TILE 0

        send_word(32'h00000011, 0);
        send_word(32'h11111111, 0);
        send_word(32'h22222222, 0);
        send_word(32'h33333333, 0);
        send_word(32'h44444444, 0);

        consume_tile(
            32'h00000011,
            128'h44444444_33333333_22222222_11111111
        );

        // TILE 1

        send_word(32'h00000022, 0);
        send_word(32'hAAAAAAAA, 0);
        send_word(32'hBBBBBBBB, 0);
        send_word(32'hCCCCCCCC, 0);
        send_word(32'hDDDDDDDD, 1);

        consume_tile(
            32'h00000022,
            128'hDDDDDDDD_CCCCCCCC_BBBBBBBB_AAAAAAAA
        );

        repeat (3) @(posedge clk);

        if (input_done && !stream_error) begin

            passed = passed + 1;

            $display("PASS: Complete multi-tile input stream");

        end

        else begin

            failed = failed + 1;

            $display("FAIL: Input stream completion");

        end

        // ====================================================
        // TEST 2: OUTPUT STREAMING
        // ====================================================

        $display("");
        $display("TEST 2: Output streaming and backpressure");

        @(negedge clk);

        core_result_data = 32'h12345678;
        core_result_valid = 1;

        @(posedge clk);

        @(negedge clk);

        core_result_valid = 0;

        // Keep TREADY low.

        repeat (4) begin

            @(posedge clk);

            if (
                m_axis_tvalid !== 1 ||
                m_axis_tdata !== 32'h12345678 ||
                m_axis_tlast !== 1 ||
                m_axis_tkeep !== 4'b1111
            ) begin

                failed = failed + 1;

                $display("FAIL: Output backpressure");

            end

        end

        if (
            m_axis_tvalid &&
            m_axis_tdata === 32'h12345678
        ) begin

            passed = passed + 1;

            $display("PASS: Output held during backpressure");

        end

        // Accept output.

        @(negedge clk);

        m_axis_tready = 1;

        @(posedge clk);

        @(negedge clk);

        m_axis_tready = 0;

        if (!m_axis_tvalid) begin

            passed = passed + 1;

            $display("PASS: Output transfer completed");

        end

        else begin

            failed = failed + 1;

            $display("FAIL: Output transfer did not complete");

        end

        // ====================================================
        // TEST 3: INVALID TLAST
        // ====================================================

        $display("");
        $display("TEST 3: Invalid TLAST detection");

        // Reset bridge.

        rst = 1;

        repeat (3) @(posedge clk);

        @(negedge clk);

        rst = 0;

        // Start one-tile job.

        k_tiles_total = 1;

        start = 1;

        @(posedge clk);

        @(negedge clk);

        start = 0;

        // TLAST incorrectly asserted on first word.

        send_word(32'h00000055, 1);

        repeat (3) @(posedge clk);

        if (stream_error) begin

            passed = passed + 1;

            $display("PASS: Invalid TLAST detected");

        end

        else begin

            failed = failed + 1;

            $display("FAIL: Invalid TLAST was not detected");

        end

        // ====================================================
        // SUMMARY
        // ====================================================

        $display("");
        $display("======================================");
        $display("AXI4-STREAM VERIFICATION SUMMARY");
        $display("======================================");

        $display("Passed: %0d", passed);
        $display("Failed: %0d", failed);

        if (failed == 0)

            $display("RESULT: ALL AXI4-STREAM TESTS PASSED");

        else

            $display("RESULT: AXI4-STREAM TESTS FAILED");

        $display("======================================");

        $finish;

    end

endmodule