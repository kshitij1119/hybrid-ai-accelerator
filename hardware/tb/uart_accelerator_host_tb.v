`timescale 1ns / 1ps

module uart_accelerator_host_tb;

    reg clk = 0;
    reg rst = 1;
    reg uart_rx_pin = 1;

    always #5 clk = ~clk;

    localparam CLKS_PER_BIT = 16;

    // ========================================================
    // AXI4-LITE INTERFACE
    // ========================================================

    wire [7:0] awaddr;
    wire awvalid;
    reg awready = 1;

    wire [31:0] wdata;
    wire [3:0] wstrb;
    wire wvalid;
    reg wready = 1;

    reg [1:0] bresp = 0;
    reg bvalid = 0;
    wire bready;

    wire [7:0] araddr;
    wire arvalid;
    reg arready = 1;

    reg [31:0] rdata = 0;
    reg [1:0] rresp = 0;
    reg rvalid = 0;
    wire rready;

    // ========================================================
    // AXI4-STREAM INTERFACE
    // ========================================================

    wire [31:0] tdata;
    wire tvalid;
    reg tready = 1;
    wire tlast;

    // ========================================================
    // HOST STATUS
    // ========================================================

    wire job_start;
    wire [7:0] k_tiles_total;

    wire lite_busy;
    wire stream_busy;
    wire stream_done;
    wire host_error;
    wire unsupported_command;

    // ========================================================
    // TEST COUNTERS
    // ========================================================

    integer write_count = 0;
    integer start_count = 0;

    integer stream_count = 0;
    integer last_count = 0;

    reg job_start_seen = 0;

    reg [31:0] stream_words [0:4];

    // ========================================================
    // DUT
    // ========================================================

    uart_accelerator_host #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) dut (
        .clk(clk),
        .rst(rst),

        .uart_rx_pin(uart_rx_pin),

        .m_axi_awaddr(awaddr),
        .m_axi_awvalid(awvalid),
        .m_axi_awready(awready),

        .m_axi_wdata(wdata),
        .m_axi_wstrb(wstrb),
        .m_axi_wvalid(wvalid),
        .m_axi_wready(wready),

        .m_axi_bresp(bresp),
        .m_axi_bvalid(bvalid),
        .m_axi_bready(bready),

        .m_axi_araddr(araddr),
        .m_axi_arvalid(arvalid),
        .m_axi_arready(arready),

        .m_axi_rdata(rdata),
        .m_axi_rresp(rresp),
        .m_axi_rvalid(rvalid),
        .m_axi_rready(rready),

        .m_axis_tdata(tdata),
        .m_axis_tvalid(tvalid),
        .m_axis_tready(tready),
        .m_axis_tlast(tlast),

        .job_start(job_start),
        .k_tiles_total(k_tiles_total),

        .lite_busy(lite_busy),
        .stream_busy(stream_busy),
        .stream_done(stream_done),
        .host_error(host_error),
        .unsupported_command(unsupported_command)
    );

    // ========================================================
    // AXI4-LITE SLAVE MODEL
    // ========================================================

    reg aw_seen = 0;
    reg w_seen = 0;

    reg [7:0] captured_addr;
    reg [31:0] captured_data;

    always @(posedge clk) begin

        if (rst) begin

            aw_seen <= 0;
            w_seen <= 0;

            bvalid <= 0;
            bresp <= 0;

            write_count <= 0;
            start_count <= 0;

            captured_addr <= 0;
            captured_data <= 0;

        end

        else begin

            if (awvalid && awready) begin
                captured_addr <= awaddr;
                aw_seen <= 1;
            end

            if (wvalid && wready) begin
                captured_data <= wdata;
                w_seen <= 1;
            end

            if (!bvalid &&
                (aw_seen || (awvalid && awready)) &&
                (w_seen || (wvalid && wready))) begin

                bvalid <= 1;
                bresp <= 2'b00;

                write_count <= write_count + 1;

                if (
                    (aw_seen ? captured_addr : awaddr) == 8'h00 &&
                    (w_seen ? captured_data : wdata) == 32'h00000001
                )
                    start_count <= start_count + 1;

                aw_seen <= 0;
                w_seen <= 0;

            end

            if (bvalid && bready)
                bvalid <= 0;

        end

    end

    // ========================================================
    // JOB START PULSE MONITOR
    // ========================================================

    always @(posedge clk) begin

        if (rst)
            job_start_seen <= 0;

        else if (job_start)
            job_start_seen <= 1;

    end

    // ========================================================
    // AXI4-STREAM MONITOR
    // ========================================================

    always @(posedge clk) begin

        if (rst) begin

            stream_count <= 0;
            last_count <= 0;

        end

        else if (tvalid && tready) begin

            if (stream_count < 5)
                stream_words[stream_count] <= tdata;

            stream_count <= stream_count + 1;

            if (tlast)
                last_count <= last_count + 1;

        end

    end

    // ========================================================
    // DEBUG MONITOR
    // ========================================================

    always @(posedge clk) begin

        if (!rst) begin

            if (dut.lite_packet_valid)
                $display(
                    "[DEBUG] Packet: cmd=%h addr=%h data=%h",
                    dut.lite_packet_command,
                    dut.lite_packet_payload[7:0],
                    dut.lite_packet_payload[39:8]
                );

            if (awvalid)
                $display("[DEBUG] AXI AW: addr=%h", awaddr);

            if (wvalid)
                $display("[DEBUG] AXI W: data=%h", wdata);

            if (bvalid && bready)
                $display("[DEBUG] AXI B response: %b", bresp);

            if (dut.lite_response_valid)
                $display(
                    "[DEBUG] Lite response: cmd=%h code=%b",
                    dut.lite_response_command,
                    dut.lite_response_code
                );

            if (job_start)
                $display("[DEBUG] JOB START PULSE DETECTED");

        end

    end

    // ========================================================
    // UART TRANSMISSION TASK
    // ========================================================

    task uart_send_byte;

        input [7:0] value;

        integer i;

        begin

            uart_rx_pin = 0;
            repeat(CLKS_PER_BIT) @(posedge clk);

            for (i = 0; i < 8; i = i + 1) begin

                uart_rx_pin = value[i];
                repeat(CLKS_PER_BIT) @(posedge clk);

            end

            uart_rx_pin = 1;
            repeat(CLKS_PER_BIT) @(posedge clk);

        end

    endtask

    // ========================================================
    // PACKET TRANSMISSION TASK
    // ========================================================

    task send_packet;

        input [7:0] command;
        input [7:0] length;
        input [159:0] payload;

        integer i;

        reg [7:0] checksum;

        begin

            checksum = command ^ length;

            for (i = 0; i < length; i = i + 1)
                checksum = checksum ^ payload[i*8 +: 8];

            uart_send_byte(8'hA5);
            uart_send_byte(command);
            uart_send_byte(length);

            for (i = 0; i < length; i = i + 1)
                uart_send_byte(payload[i*8 +: 8]);

            uart_send_byte(checksum);

            repeat(20) @(posedge clk);

        end

    endtask

    // ========================================================
    // MAIN TEST
    // ========================================================

    reg [159:0] payload;

    initial begin

        $dumpfile("build/uart_accelerator_host.vcd");
        $dumpvars(0, uart_accelerator_host_tb);

        $display("");
        $display("==========================================");
        $display("UART ACCELERATOR HOST INTEGRATION TEST");
        $display("==========================================");

        // RESET

        repeat(10) @(posedge clk);
        rst = 0;
        repeat(10) @(posedge clk);

        // ----------------------------------------------------
        // TEST 1: K_TILE CONFIGURATION
        // ----------------------------------------------------

        $display("");
        $display("TEST 1: K_TILE CONFIGURATION");

        payload = 0;

        payload[7:0]   = 8'h10;
        payload[15:8]  = 8'h01;
        payload[23:16] = 8'h00;
        payload[31:24] = 8'h00;
        payload[39:32] = 8'h00;

        send_packet(8'h01, 8'd5, payload);

        wait(write_count == 1);
        wait(!lite_busy);

        repeat(5) @(posedge clk);

        if (k_tiles_total == 1)
            $display("PASS: K_TILES configured to 1");
        else
            $fatal(1, "FAIL: K_TILES incorrect: %0d",
                   k_tiles_total);

        // ----------------------------------------------------
        // TEST 2: ACCELERATOR START
        // ----------------------------------------------------

        $display("");
        $display("TEST 2: ACCELERATOR START");

        payload = 0;

        payload[7:0]   = 8'h00;
        payload[15:8]  = 8'h01;
        payload[23:16] = 8'h00;
        payload[31:24] = 8'h00;
        payload[39:32] = 8'h00;

        send_packet(8'h01, 8'd5, payload);

        wait(start_count == 1);
        wait(job_start_seen == 1);

        $display("PASS: CONTROL write accepted");
        $display("PASS: Job-start pulse generated");

        repeat(2) @(posedge clk);

        if (job_start === 0)
            $display("PASS: Job-start pulse completed");
        else
            $fatal(1, "FAIL: Job-start pulse did not clear");

        // ----------------------------------------------------
        // TEST 3: AXI4-STREAM TILE TRANSFER
        // ----------------------------------------------------

        $display("");
        $display("TEST 3: AXI4-STREAM TILE TRANSFER");

        payload = 0;

        payload[31:0]    = 32'h11111111;
        payload[63:32]   = 32'h22222222;
        payload[95:64]   = 32'h33333333;
        payload[127:96]  = 32'h44444444;
        payload[159:128] = 32'h55555555;

        send_packet(8'h10, 8'd20, payload);

        wait(stream_count == 5);

        repeat(5) @(posedge clk);

        if (stream_words[0] !== 32'h11111111)
            $fatal(1, "FAIL: Activation word incorrect");

        if (stream_words[1] !== 32'h22222222)
            $fatal(1, "FAIL: Weight word 0 incorrect");

        if (stream_words[2] !== 32'h33333333)
            $fatal(1, "FAIL: Weight word 1 incorrect");

        if (stream_words[3] !== 32'h44444444)
            $fatal(1, "FAIL: Weight word 2 incorrect");

        if (stream_words[4] !== 32'h55555555)
            $fatal(1, "FAIL: Weight word 3 incorrect");

        $display("PASS: All five stream words correct");

        if (last_count == 1)
            $display("PASS: TLAST asserted exactly once");
        else
            $fatal(1, "FAIL: TLAST count = %0d", last_count);

        // ----------------------------------------------------
        // TEST 4: ERROR STATUS
        // ----------------------------------------------------

        $display("");
        $display("TEST 4: HOST ERROR STATUS");

        if (!host_error)
            $display("PASS: No host errors");
        else
            $fatal(1, "FAIL: Host reported an error");

        if (!unsupported_command)
            $display("PASS: No unsupported command detected");
        else
            $fatal(1, "FAIL: Unsupported command detected");

        // ----------------------------------------------------
        // SUMMARY
        // ----------------------------------------------------

        $display("");
        $display("==========================================");
        $display("UART HOST INTEGRATION TEST PASSED");
        $display("AXI-Lite writes: %0d", write_count);
        $display("Stream transfers: %0d", stream_count);
        $display("TLAST transfers: %0d", last_count);
        $display("==========================================");

        $finish;

    end

    // ========================================================
    // TIMEOUT DIAGNOSTICS
    // ========================================================

    initial begin

        #100000000;

        $display("");
        $display("========== TIMEOUT DIAGNOSTICS ==========");

        $display("AXI writes       : %0d", write_count);
        $display("Start writes     : %0d", start_count);
        $display("K tiles          : %0d", k_tiles_total);

        $display("Lite busy        : %b", lite_busy);
        $display("Pending write    : %b", dut.pending_write);
        $display("Pending start    : %b", dut.pending_start);

        $display("Lite response    : %b", dut.lite_response_valid);
        $display("Response command : %h", dut.lite_response_command);

        $display("Job start        : %b", job_start);
        $display("Job start seen   : %b", job_start_seen);

        $display("Stream busy      : %b", stream_busy);
        $display("Stream count     : %0d", stream_count);
        $display("TLAST count      : %0d", last_count);

        $display("=========================================");

        $fatal(1, "UART HOST INTEGRATION TIMEOUT");

    end

endmodule