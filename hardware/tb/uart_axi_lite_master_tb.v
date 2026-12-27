`timescale 1ns / 1ps

module uart_axi_lite_master_tb;

    reg clk;
    reg rst;

    reg [7:0] packet_command;
    reg [7:0] packet_length;
    reg [159:0] packet_payload;
    reg packet_valid;

    wire [7:0] m_axi_awaddr;
    wire m_axi_awvalid;
    reg m_axi_awready;

    wire [31:0] m_axi_wdata;
    wire [3:0] m_axi_wstrb;
    wire m_axi_wvalid;
    reg m_axi_wready;

    reg [1:0] m_axi_bresp;
    reg m_axi_bvalid;
    wire m_axi_bready;

    wire [7:0] m_axi_araddr;
    wire m_axi_arvalid;
    reg m_axi_arready;

    reg [31:0] m_axi_rdata;
    reg [1:0] m_axi_rresp;
    reg m_axi_rvalid;
    wire m_axi_rready;

    wire response_valid;
    wire [7:0] response_command;
    wire [31:0] response_data;
    wire [1:0] response_code;

    wire busy;
    wire command_error;

    integer checks_passed;
    integer checks_failed;

    reg response_seen;

    reg [7:0] captured_command;
    reg [31:0] captured_data;
    reg [1:0] captured_code;

    initial clk = 0;
    always #5 clk = ~clk;

    uart_axi_lite_master dut (
        .clk(clk),
        .rst(rst),

        .packet_command(packet_command),
        .packet_length(packet_length),
        .packet_payload(packet_payload),
        .packet_valid(packet_valid),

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

        .response_valid(response_valid),
        .response_command(response_command),
        .response_data(response_data),
        .response_code(response_code),

        .busy(busy),
        .command_error(command_error)
    );

    // Capture response pulses.
    always @(posedge clk) begin
        if (rst) begin
            response_seen = 0;
            captured_command = 0;
            captured_data = 0;
            captured_code = 0;
        end else if (response_valid) begin
            response_seen = 1;
            captured_command = response_command;
            captured_data = response_data;
            captured_code = response_code;
        end
    end

    task send_packet;
        input [7:0] command;
        input [7:0] length;
        input [7:0] address;
        input [31:0] data;

        begin
            @(negedge clk);

            packet_command = command;
            packet_length = length;
            packet_payload = 0;

            packet_payload[7:0] = address;
            packet_payload[15:8] = data[7:0];
            packet_payload[23:16] = data[15:8];
            packet_payload[31:24] = data[23:16];
            packet_payload[39:32] = data[31:24];

            packet_valid = 1;

            @(negedge clk);
            packet_valid = 0;
        end
    endtask

    task check_result;
        input condition;
        input [8*100-1:0] description;

        begin
            if (condition === 1'b1) begin
                checks_passed = checks_passed + 1;
                $display("PASS: %0s", description);
            end else begin
                checks_failed = checks_failed + 1;
                $display("FAIL: %0s", description);
            end
        end
    endtask

    initial begin

        rst = 1;

        packet_command = 0;
        packet_length = 0;
        packet_payload = 0;
        packet_valid = 0;

        m_axi_awready = 0;
        m_axi_wready = 0;
        m_axi_bresp = 0;
        m_axi_bvalid = 0;

        m_axi_arready = 0;
        m_axi_rdata = 0;
        m_axi_rresp = 0;
        m_axi_rvalid = 0;

        checks_passed = 0;
        checks_failed = 0;

        response_seen = 0;
        captured_command = 0;
        captured_data = 0;
        captured_code = 0;

        repeat (5) @(negedge clk);
        rst = 0;

        repeat (3) @(negedge clk);

        $display("");
        $display("====================================");
        $display("UART AXI4-LITE MASTER VERIFICATION");
        $display("====================================");

        // ====================================================
        // TEST 1: ADDRESS ACCEPTED BEFORE WRITE DATA
        // ====================================================

        $display("");
        $display("TEST 1: AW before W");

        response_seen = 0;

        send_packet(8'h01, 8'd5, 8'h08, 32'h12345678);

        wait (m_axi_awvalid);

        check_result(
            m_axi_awaddr == 8'h08,
            "Write address is correct"
        );

        // Accept address first.
        @(negedge clk);
        m_axi_awready = 1;

        @(negedge clk);
        m_axi_awready = 0;

        // Data remains pending.
        repeat (3) @(negedge clk);

        check_result(
            m_axi_wvalid && m_axi_wdata == 32'h12345678,
            "Write data held while WREADY is low"
        );

        // Accept data.
        m_axi_wready = 1;

        @(negedge clk);
        m_axi_wready = 0;

        wait (m_axi_bready);

        // Delay write response.
        repeat (3) @(negedge clk);

        m_axi_bresp = 2'b00;
        m_axi_bvalid = 1;

        @(negedge clk);
        m_axi_bvalid = 0;

        repeat (3) @(negedge clk);

        check_result(
            response_seen &&
            captured_command == 8'h01 &&
            captured_code == 2'b00,
            "Write response received successfully"
        );

        // ====================================================
        // TEST 2: WRITE DATA BEFORE ADDRESS
        // ====================================================

        $display("");
        $display("TEST 2: W before AW");

        response_seen = 0;

        send_packet(8'h01, 8'd5, 8'h20, 32'hAABBCCDD);

        wait (m_axi_wvalid);

        @(negedge clk);
        m_axi_wready = 1;

        @(negedge clk);
        m_axi_wready = 0;

        repeat (3) @(negedge clk);

        check_result(
            m_axi_awvalid && m_axi_awaddr == 8'h20,
            "Address held while AWREADY is low"
        );

        @(negedge clk);
        m_axi_awready = 1;

        @(negedge clk);
        m_axi_awready = 0;

        wait (m_axi_bready);

        m_axi_bresp = 2'b00;
        m_axi_bvalid = 1;

        @(negedge clk);
        m_axi_bvalid = 0;

        repeat (3) @(negedge clk);

        check_result(
            response_seen &&
            captured_command == 8'h01,
            "Second write completed"
        );

        // ====================================================
        // TEST 3: READ TRANSACTION
        // ====================================================

        $display("");
        $display("TEST 3: AXI read");

        response_seen = 0;

        send_packet(8'h02, 8'd1, 8'h04, 32'd0);

        wait (m_axi_arvalid);

        check_result(
            m_axi_araddr == 8'h04,
            "Read address is correct"
        );

        @(negedge clk);
        m_axi_arready = 1;

        @(negedge clk);
        m_axi_arready = 0;

        wait (m_axi_rready);

        // Delay read response.
        repeat (3) @(negedge clk);

        m_axi_rdata = 32'h0000000A;
        m_axi_rresp = 2'b00;
        m_axi_rvalid = 1;

        @(negedge clk);
        m_axi_rvalid = 0;

        repeat (3) @(negedge clk);

        check_result(
            response_seen &&
            captured_command == 8'h02 &&
            captured_data == 32'h0000000A &&
            captured_code == 2'b00,
            "Read data and response captured correctly"
        );

        // ====================================================
        // TEST 4: WRITE ERROR RESPONSE
        // ====================================================

        $display("");
        $display("TEST 4: AXI error response");

        response_seen = 0;

        send_packet(8'h01, 8'd5, 8'hFF, 32'hDEADBEEF);

        wait (m_axi_awvalid && m_axi_wvalid);

        @(negedge clk);
        m_axi_awready = 1;
        m_axi_wready = 1;

        @(negedge clk);
        m_axi_awready = 0;
        m_axi_wready = 0;

        wait (m_axi_bready);

        m_axi_bresp = 2'b10;
        m_axi_bvalid = 1;

        @(negedge clk);
        m_axi_bvalid = 0;

        repeat (3) @(negedge clk);

        check_result(
            response_seen &&
            captured_code == 2'b10,
            "AXI write error response captured"
        );

        check_result(
            command_error,
            "AXI write error flagged"
        );

        // ====================================================
        // RESULTS
        // ====================================================

        $display("");
        $display("====================================");
        $display("CHECKS PASSED: %0d", checks_passed);
        $display("CHECKS FAILED: %0d", checks_failed);
        $display("====================================");

        if (checks_failed == 0 && checks_passed == 9) begin
            $display("RESULT: UART AXI MASTER VERIFIED");
        end else begin
            $fatal(1, "UART AXI master verification failed");
        end

        $finish;

    end

    initial begin
        #200000;
        $fatal(1, "AXI master testbench timeout");
    end

endmodule
