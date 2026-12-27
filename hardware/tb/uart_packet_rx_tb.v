`timescale 1ns / 1ps

module uart_packet_rx_tb;

    reg clk;
    reg rst;

    reg [7:0] byte_data;
    reg byte_valid;

    wire [7:0] packet_command;
    wire [7:0] packet_length;
    wire [159:0] packet_payload;

    wire packet_valid;
    wire packet_error;

    reg seen_valid;
    reg seen_error;

    reg [7:0] captured_command;
    reg [7:0] captured_length;

    integer checks_passed;
    integer checks_failed;

    initial clk = 0;
    always #5 clk = ~clk;

    uart_packet_rx dut (
        .clk(clk),
        .rst(rst),
        .byte_data(byte_data),
        .byte_valid(byte_valid),
        .packet_command(packet_command),
        .packet_length(packet_length),
        .packet_payload(packet_payload),
        .packet_valid(packet_valid),
        .packet_error(packet_error)
    );

    // Capture one-cycle status pulses.
    always @(posedge clk) begin
        if (rst) begin
            seen_valid = 0;
            seen_error = 0;
            captured_command = 0;
            captured_length = 0;
        end else begin
            if (packet_valid) begin
                seen_valid = 1;
                captured_command = packet_command;
                captured_length = packet_length;
            end

            if (packet_error)
                seen_error = 1;
        end
    end

    task send_byte;
        input [7:0] value;
        begin
            @(negedge clk);
            byte_data = value;
            byte_valid = 1;

            @(negedge clk);
            byte_valid = 0;
        end
    endtask

    task send_packet;
        input [7:0] command;
        input [7:0] length;
        input integer corrupt_checksum;

        integer j;
        reg [7:0] current_byte;
        reg [7:0] check;

        begin
            @(negedge clk);
            seen_valid = 0;
            seen_error = 0;

            check = command ^ length;

            send_byte(8'hA5);
            send_byte(command);
            send_byte(length);

            for (j = 0; j < length; j = j + 1) begin
                current_byte = (j * 8'h13) + 8'h21;
                check = check ^ current_byte;
                send_byte(current_byte);
            end

            if (corrupt_checksum != 0)
                check = check ^ 8'hFF;

            send_byte(check);

            repeat (3) @(negedge clk);
        end
    endtask

    initial begin

        rst = 1;
        byte_data = 0;
        byte_valid = 0;

        seen_valid = 0;
        seen_error = 0;

        captured_command = 0;
        captured_length = 0;

        checks_passed = 0;
        checks_failed = 0;

        repeat (5) @(negedge clk);
        rst = 0;

        repeat (3) @(negedge clk);

        $display("");
        $display("====================================");
        $display("UART PACKET RECEIVER VERIFICATION");
        $display("====================================");

        // TEST 1: AXI WRITE

        send_packet(8'h01, 8'd5, 0);

        if (seen_valid &&
            captured_command == 8'h01 &&
            captured_length == 8'd5) begin

            checks_passed = checks_passed + 1;
            $display("PASS: AXI write packet");

        end else begin

            checks_failed = checks_failed + 1;
            $display("FAIL: AXI write packet");

        end

        // TEST 2: AXI READ

        send_packet(8'h02, 8'd1, 0);

        if (seen_valid &&
            captured_command == 8'h02 &&
            captured_length == 8'd1) begin

            checks_passed = checks_passed + 1;
            $display("PASS: AXI read packet");

        end else begin

            checks_failed = checks_failed + 1;
            $display("FAIL: AXI read packet");

        end

        // TEST 3: ACCELERATOR TILE

        send_packet(8'h10, 8'd20, 0);

        if (seen_valid &&
            captured_command == 8'h10 &&
            captured_length == 8'd20) begin

            checks_passed = checks_passed + 1;
            $display("PASS: Accelerator tile packet");

        end else begin

            checks_failed = checks_failed + 1;
            $display("FAIL: Accelerator tile packet");

        end

        // TEST 4: INVALID CHECKSUM

        send_packet(8'h01, 8'd5, 1);

        if (seen_error && !seen_valid) begin

            checks_passed = checks_passed + 1;
            $display("PASS: Invalid checksum rejected");

        end else begin

            checks_failed = checks_failed + 1;
            $display("FAIL: Invalid checksum accepted");

        end

        // TEST 5: INVALID LENGTH

        @(negedge clk);
        seen_valid = 0;
        seen_error = 0;

        send_byte(8'hA5);
        send_byte(8'h01);
        send_byte(8'd10);

        repeat (3) @(negedge clk);

        if (seen_error && !seen_valid) begin

            checks_passed = checks_passed + 1;
            $display("PASS: Invalid packet length rejected");

        end else begin

            checks_failed = checks_failed + 1;
            $display("FAIL: Invalid packet length accepted");

        end

        $display("");
        $display("Checks passed: %0d", checks_passed);
        $display("Checks failed: %0d", checks_failed);

        if (checks_passed == 5 && checks_failed == 0) begin
            $display("RESULT: UART PACKET RECEIVER VERIFIED");
        end else begin
            $fatal(1, "UART packet receiver verification failed");
        end

        $finish;
    end

    initial begin
        #1000000;
        $fatal(1, "UART packet receiver timeout");
    end

endmodule