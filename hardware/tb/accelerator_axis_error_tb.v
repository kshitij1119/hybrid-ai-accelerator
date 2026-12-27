`timescale 1ns / 1ps

module accelerator_axis_error_tb;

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

    integer timeout_count;

    initial clk = 0;
    always #5 clk = ~clk;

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

    task reset_dut;
        begin
            @(negedge clk);
            rst = 1;
            start = 0;
            s_axis_tvalid = 0;
            s_axis_tlast = 0;
            tile_ready = 0;
            core_result_valid = 0;

            repeat (4) @(posedge clk);

            @(negedge clk);
            rst = 0;

            repeat (2) @(posedge clk);
        end
    endtask

    task start_job;
        input [7:0] tiles;
        begin
            @(negedge clk);
            k_tiles_total = tiles;
            start = 1;

            @(negedge clk);
            start = 0;

            repeat (2) @(posedge clk);
        end
    endtask

    task send_word;
        input [31:0] data;
        input last;

        integer count;
        reg accepted;

        begin
            accepted = 0;
            count = 0;

            @(negedge clk);
            s_axis_tdata = data;
            s_axis_tlast = last;
            s_axis_tvalid = 1;

            while (!accepted && count < 100) begin
                @(posedge clk);

                if (s_axis_tvalid && s_axis_tready)
                    accepted = 1;

                count = count + 1;
            end

            @(negedge clk);
            s_axis_tvalid = 0;
            s_axis_tlast = 0;

            if (!accepted) begin
                $display("FAIL: Input handshake timeout");
                failed = failed + 1;
            end
        end
    endtask

    task check_error;
        input expected;
        input [255:0] description;

        begin
            repeat (3) @(posedge clk);

            if (stream_error === expected) begin
                $display("PASS: %0s", description);
                passed = passed + 1;
            end else begin
                $display(
                    "FAIL: %0s (stream_error=%b)",
                    description,
                    stream_error
                );
                failed = failed + 1;
            end
        end
    endtask

    initial begin

        passed = 0;
        failed = 0;

        rst = 1;
        start = 0;
        k_tiles_total = 1;

        s_axis_tdata = 0;
        s_axis_tvalid = 0;
        s_axis_tlast = 0;

        tile_ready = 0;

        core_result_valid = 0;
        core_result_data = 0;

        m_axis_tready = 0;

        $display("");
        $display("========================================");
        $display("AXI4-STREAM ERROR HANDLING TEST");
        $display("========================================");

        // TEST 1: Early TLAST
        reset_dut();
        start_job(1);

        send_word(32'h01010101, 1'b1);

        check_error(
            1'b1,
            "Early TLAST detected"
        );

        // TEST 2: Missing TLAST
        reset_dut();
        start_job(1);

        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);

        check_error(
            1'b1,
            "Missing final TLAST detected"
        );

        // TEST 3: Correct packet
        reset_dut();
        start_job(1);

        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b0);
        send_word(32'h01010101, 1'b1);

        check_error(
            1'b0,
            "Correct packet accepted without error"
        );

        if (tile_valid !== 1'b1) begin
            $display("FAIL: Completed tile was not presented");
            failed = failed + 1;
        end else begin
            $display("PASS: Completed tile presented to accelerator");
            passed = passed + 1;
        end

        $display("");
        $display("========================================");
        $display("STREAM ERROR TEST SUMMARY");
        $display("Checks passed: %0d", passed);
        $display("Checks failed: %0d", failed);

        if (failed == 0)
            $display("RESULT: STREAM ERROR TESTS PASSED");
        else
            $display("RESULT: STREAM ERROR TESTS FAILED");

        $display("========================================");

        #30;
        $finish;
    end

endmodule