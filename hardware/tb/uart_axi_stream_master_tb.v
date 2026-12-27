`timescale 1ns / 1ps

module uart_axi_stream_master_tb;

    reg clk = 0;
    reg rst = 1;

    reg job_start = 0;
    reg [7:0] k_tiles_total = 0;

    wire busy;
    wire done;
    wire command_error;

    reg [7:0] packet_command = 0;
    reg [7:0] packet_length = 0;
    reg [159:0] packet_payload = 0;
    reg packet_valid = 0;

    wire [31:0] m_axis_tdata;
    wire m_axis_tvalid;
    reg m_axis_tready = 0;
    wire m_axis_tlast;

    integer checks_passed = 0;
    integer checks_failed = 0;
    integer received = 0;

    reg done_seen = 0;

    reg [31:0] expected [0:9];
    reg expected_last [0:9];

    always #5 clk = ~clk;

    // ========================================================
    // DUT
    // ========================================================

    uart_axi_stream_master dut (
        .clk(clk),
        .rst(rst),

        .job_start(job_start),
        .k_tiles_total(k_tiles_total),

        .busy(busy),
        .done(done),
        .command_error(command_error),

        .packet_command(packet_command),
        .packet_length(packet_length),
        .packet_payload(packet_payload),
        .packet_valid(packet_valid),

        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast(m_axis_tlast)
    );

    // ========================================================
    // CAPTURE COMPLETION PULSE
    // ========================================================

    always @(posedge clk) begin

        if (rst)
            done_seen <= 0;

        else if (done)
            done_seen <= 1;

    end

    // ========================================================
    // CHECK TASK
    // ========================================================

    task check_result;

        input condition;
        input [255:0] message;

        begin

            if (condition) begin

                $display("PASS: %0s", message);

                checks_passed = checks_passed + 1;

            end

            else begin

                $display("FAIL: %0s", message);

                checks_failed = checks_failed + 1;

            end

        end

    endtask

    // ========================================================
    // AXI TRANSFER MONITOR
    // ========================================================

    always @(posedge clk) begin

        if (!rst && m_axis_tvalid && m_axis_tready) begin

            if (received < 10) begin

                if (m_axis_tdata !== expected[received]) begin

                    $display(
                        "FAIL: Data[%0d] expected %h got %h",
                        received,
                        expected[received],
                        m_axis_tdata
                    );

                    checks_failed = checks_failed + 1;

                end

                else begin

                    $display(
                        "PASS: Data[%0d] = %h",
                        received,
                        m_axis_tdata
                    );

                    checks_passed = checks_passed + 1;

                end

                if (m_axis_tlast !== expected_last[received]) begin

                    $display(
                        "FAIL: TLAST[%0d] expected %b got %b",
                        received,
                        expected_last[received],
                        m_axis_tlast
                    );

                    checks_failed = checks_failed + 1;

                end

                else begin

                    $display(
                        "PASS: TLAST[%0d] = %b",
                        received,
                        m_axis_tlast
                    );

                    checks_passed = checks_passed + 1;

                end

            end

            else begin

                $display("FAIL: Unexpected extra AXI transfer");

                checks_failed = checks_failed + 1;

            end

            received = received + 1;

        end

    end

    // ========================================================
    // SEND UART PACKET
    // ========================================================

    task send_packet;

        input [159:0] payload;

        begin

            @(negedge clk);

            packet_command = 8'h10;
            packet_length = 8'd20;
            packet_payload = payload;
            packet_valid = 1;

            @(negedge clk);

            packet_valid = 0;

        end

    endtask

    // ========================================================
    // MAIN TEST
    // ========================================================

    integer i;

    initial begin

        $display("");
        $display("========================================");
        $display("UART AXI4-STREAM MASTER VERIFICATION");
        $display("========================================");

        // ----------------------------------------------------
        // EXPECTED DATA
        // ----------------------------------------------------

        expected[0] = 32'h11111111;
        expected[1] = 32'hA0000001;
        expected[2] = 32'hA0000002;
        expected[3] = 32'hA0000003;
        expected[4] = 32'hA0000004;

        expected[5] = 32'h22222222;
        expected[6] = 32'hB0000001;
        expected[7] = 32'hB0000002;
        expected[8] = 32'hB0000003;
        expected[9] = 32'hB0000004;

        for (i = 0; i < 10; i = i + 1)
            expected_last[i] = (i == 9);

        // ----------------------------------------------------
        // RESET
        // ----------------------------------------------------

        repeat (5) @(negedge clk);

        rst = 0;

        // ----------------------------------------------------
        // START TWO-TILE JOB
        // ----------------------------------------------------

        @(negedge clk);

        k_tiles_total = 2;
        job_start = 1;

        @(negedge clk);

        job_start = 0;

        check_result(
            busy,
            "Job entered busy state"
        );

        // ----------------------------------------------------
        // TILE 0
        // ----------------------------------------------------

        $display("");
        $display("TEST 1: First tile transfer");

        send_packet({
            32'hA0000004,
            32'hA0000003,
            32'hA0000002,
            32'hA0000001,
            32'h11111111
        });

        // ----------------------------------------------------
        // BACKPRESSURE
        // ----------------------------------------------------

        repeat (4) @(negedge clk);

        check_result(
            m_axis_tvalid &&
            m_axis_tdata == 32'h11111111,
            "TVALID and TDATA held during backpressure"
        );

        // ----------------------------------------------------
        // RELEASE BACKPRESSURE
        // ----------------------------------------------------

        m_axis_tready = 1;

        wait(received == 5);

        // ----------------------------------------------------
        // TILE 1
        // ----------------------------------------------------

        $display("");
        $display("TEST 2: Second tile transfer");

        send_packet({
            32'hB0000004,
            32'hB0000003,
            32'hB0000002,
            32'hB0000001,
            32'h22222222
        });

        wait(received == 10);

        // Wait for completion to be captured.
        wait(done_seen == 1);

        repeat (2) @(negedge clk);

        // ----------------------------------------------------
        // FINAL CHECKS
        // ----------------------------------------------------

        check_result(
            !command_error,
            "No command errors"
        );

        check_result(
            !busy,
            "Job completed and busy cleared"
        );

        check_result(
            done_seen,
            "Completion pulse asserted"
        );

        check_result(
            received == 10,
            "Exactly ten AXI transfers received"
        );

        // ----------------------------------------------------
        // RESULTS
        // ----------------------------------------------------

        $display("");
        $display("========================================");
        $display("CHECKS PASSED: %0d", checks_passed);
        $display("CHECKS FAILED: %0d", checks_failed);
        $display("========================================");

        if (checks_failed == 0 && checks_passed == 26) begin

            $display("RESULT: UART AXI STREAM MASTER VERIFIED");

        end

        else begin

            $fatal(1, "UART AXI Stream verification failed");

        end

        $finish;

    end

    // ========================================================
    // TIMEOUT
    // ========================================================

    initial begin

        #100000;

        $fatal(1, "UART AXI Stream testbench timeout");

    end

endmodule