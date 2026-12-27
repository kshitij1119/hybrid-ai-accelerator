`timescale 1ns / 1ps

module uart_loopback_tb;

    reg clk;
    reg rst;

    reg [7:0] tx_data;
    reg tx_valid;

    wire uart_line;
    wire tx_busy;

    wire [7:0] rx_data;
    wire rx_valid;

    integer checks_passed;
    integer checks_failed;

    initial clk = 0;
    always #5 clk = ~clk;

    uart_tx #(
        .CLKS_PER_BIT(16)
    ) transmitter (
        .clk(clk),
        .rst(rst),
        .data_in(tx_data),
        .data_valid(tx_valid),
        .tx(uart_line),
        .busy(tx_busy)
    );

    uart_rx #(
        .CLKS_PER_BIT(16)
    ) receiver (
        .clk(clk),
        .rst(rst),
        .rx(uart_line),
        .data_out(rx_data),
        .data_valid(rx_valid)
    );

    task transmit_byte;
        input [7:0] value;

        begin
            // Ensure transmitter is ready.
            wait (tx_busy === 1'b0);
            repeat (4) @(negedge clk);

            // Send one byte.
            tx_data = value;
            tx_valid = 1'b1;

            @(negedge clk);
            tx_valid = 1'b0;

            // Wait for receiver.
            wait (rx_valid === 1'b1);

            if (rx_data === value) begin
                checks_passed = checks_passed + 1;

                $display(
                    "PASS: TX/RX received 0x%02h",
                    rx_data
                );
            end else begin
                checks_failed = checks_failed + 1;

                $display(
                    "FAIL: Expected 0x%02h, received 0x%02h",
                    value,
                    rx_data
                );
            end

            // Wait until transmission is fully complete.
            wait (tx_busy === 1'b0);
            repeat (4) @(negedge clk);
        end
    endtask

    initial begin

        rst = 1'b1;
        tx_data = 0;
        tx_valid = 0;

        checks_passed = 0;
        checks_failed = 0;

        repeat (5) @(negedge clk);
        rst = 1'b0;

        repeat (5) @(negedge clk);

        $display("");
        $display("====================================");
        $display("UART LOOPBACK VERIFICATION");
        $display("====================================");

        transmit_byte(8'hA5);
        transmit_byte(8'h3C);
        transmit_byte(8'h00);
        transmit_byte(8'hFF);
        transmit_byte(8'h81);

        $display("");
        $display("Checks passed: %0d", checks_passed);
        $display("Checks failed: %0d", checks_failed);

        if (checks_passed == 5 && checks_failed == 0) begin
            $display("RESULT: UART LOOPBACK VERIFIED");
        end else begin
            $display("RESULT: UART LOOPBACK FAILED");
            $fatal(1);
        end

        $finish;
    end

    initial begin
        #200000;

        $display("");
        $display("FAIL: UART simulation timeout");
        $display("TX busy: %b", tx_busy);
        $display("UART line: %b", uart_line);
        $display("RX valid: %b", rx_valid);
        $display("RX data: %h", rx_data);

        $fatal(1);
    end

endmodule