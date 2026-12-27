`timescale 1ns / 1ps

module uart_packet_dispatcher_tb;

    reg clk = 0;
    reg rst = 1;

    reg [7:0] packet_command = 0;
    reg [7:0] packet_length = 0;
    reg [159:0] packet_payload = 0;
    reg packet_valid = 0;

    wire [7:0] lite_packet_command;
    wire [7:0] lite_packet_length;
    wire [159:0] lite_packet_payload;
    wire lite_packet_valid;

    wire [7:0] stream_packet_command;
    wire [7:0] stream_packet_length;
    wire [159:0] stream_packet_payload;
    wire stream_packet_valid;

    wire unsupported_command;

    integer checks_passed = 0;
    integer checks_failed = 0;

    always #5 clk = ~clk;

    // ========================================================
    // DUT
    // ========================================================

    uart_packet_dispatcher dut (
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
    // MAIN TEST
    // ========================================================

    initial begin

        $display("");
        $display("========================================");
        $display("UART PACKET DISPATCHER VERIFICATION");
        $display("========================================");

        repeat (4) @(negedge clk);
        rst = 0;

        // ----------------------------------------------------
        // TEST 1: AXI4-LITE WRITE
        // ----------------------------------------------------

        $display("");
        $display("TEST 1: AXI4-Lite write routing");

        @(negedge clk);

        packet_command = 8'h01;
        packet_length = 8'd5;
        packet_payload = 160'h123456789ABCDEF0123456789ABCDEF012345678;
        packet_valid = 1;

        #1;

        check_result(
            lite_packet_valid,
            "Write packet routed to AXI-Lite"
        );

        check_result(
            !stream_packet_valid,
            "Write packet blocked from AXI-Stream"
        );

        check_result(
            lite_packet_command == 8'h01 &&
            lite_packet_length == 8'd5 &&
            lite_packet_payload == packet_payload,
            "Write packet data preserved"
        );

        @(negedge clk);
        packet_valid = 0;

        // ----------------------------------------------------
        // TEST 2: AXI4-LITE READ
        // ----------------------------------------------------

        $display("");
        $display("TEST 2: AXI4-Lite read routing");

        @(negedge clk);

        packet_command = 8'h02;
        packet_length = 8'd1;
        packet_payload = 160'h1234;
        packet_valid = 1;

        #1;

        check_result(
            lite_packet_valid,
            "Read packet routed to AXI-Lite"
        );

        check_result(
            !stream_packet_valid,
            "Read packet blocked from AXI-Stream"
        );

        check_result(
            lite_packet_command == 8'h02 &&
            lite_packet_length == 8'd1 &&
            lite_packet_payload == packet_payload,
            "Read packet data preserved"
        );

        @(negedge clk);
        packet_valid = 0;

        // ----------------------------------------------------
        // TEST 3: ACCELERATOR TILE
        // ----------------------------------------------------

        $display("");
        $display("TEST 3: Accelerator tile routing");

        @(negedge clk);

        packet_command = 8'h10;
        packet_length = 8'd20;
        packet_payload = 160'hAABBCCDDEEFF00112233445566778899AABBCCDD;
        packet_valid = 1;

        #1;

        check_result(
            stream_packet_valid,
            "Tile packet routed to AXI-Stream"
        );

        check_result(
            !lite_packet_valid,
            "Tile packet blocked from AXI-Lite"
        );

        check_result(
            stream_packet_command == 8'h10 &&
            stream_packet_length == 8'd20 &&
            stream_packet_payload == packet_payload,
            "Tile packet data preserved"
        );

        @(negedge clk);
        packet_valid = 0;

        // ----------------------------------------------------
        // TEST 4: UNSUPPORTED COMMAND
        // ----------------------------------------------------

        $display("");
        $display("TEST 4: Unsupported command");

        @(negedge clk);

        packet_command = 8'h55;
        packet_length = 8'd3;
        packet_valid = 1;

        #1;

        check_result(
            !lite_packet_valid && !stream_packet_valid,
            "Unsupported packet blocked from both masters"
        );

        @(posedge clk);
        #1;

        check_result(
            unsupported_command,
            "Unsupported command flag asserted"
        );

        @(negedge clk);
        packet_valid = 0;

        @(posedge clk);
        #1;

        check_result(
            !unsupported_command,
            "Unsupported command flag cleared"
        );

        // ----------------------------------------------------
        // TEST 5: RESET
        // ----------------------------------------------------

        $display("");
        $display("TEST 5: Reset");

        @(negedge clk);
        rst = 1;

        @(negedge clk);
        rst = 0;

        check_result(
            !unsupported_command,
            "Reset clears unsupported command flag"
        );

        // ----------------------------------------------------
        // RESULTS
        // ----------------------------------------------------

        $display("");
        $display("========================================");
        $display("CHECKS PASSED: %0d", checks_passed);
        $display("CHECKS FAILED: %0d", checks_failed);
        $display("========================================");

        if (checks_failed == 0 && checks_passed == 12) begin
            $display("RESULT: UART PACKET DISPATCHER VERIFIED");
        end
        else begin
            $fatal(1, "UART packet dispatcher verification failed");
        end

        $finish;

    end

    initial begin
        #100000;
        $fatal(1, "Dispatcher testbench timeout");
    end

endmodule