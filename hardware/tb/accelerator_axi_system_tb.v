`timescale 1ns / 1ps

module accelerator_axi_system_tb;

    // ========================================================
    // CLOCK AND RESET
    // ========================================================

    reg clk;
    reg rst;

    initial clk = 0;
    always #5 clk = ~clk;

    // ========================================================
    // AXI4-LITE SIGNALS
    // ========================================================

    reg [7:0] s_axi_awaddr;
    reg s_axi_awvalid;
    wire s_axi_awready;

    reg [31:0] s_axi_wdata;
    reg [3:0] s_axi_wstrb;
    reg s_axi_wvalid;
    wire s_axi_wready;

    wire [1:0] s_axi_bresp;
    wire s_axi_bvalid;
    reg s_axi_bready;

    reg [7:0] s_axi_araddr;
    reg s_axi_arvalid;
    wire s_axi_arready;

    wire [31:0] s_axi_rdata;
    wire [1:0] s_axi_rresp;
    wire s_axi_rvalid;
    reg s_axi_rready;

    // ========================================================
    // AXI4-STREAM INPUT
    // ========================================================

    reg [31:0] s_axis_tdata;
    reg s_axis_tvalid;
    wire s_axis_tready;
    reg s_axis_tlast;

    // ========================================================
    // AXI4-STREAM OUTPUT
    // ========================================================

    wire [31:0] m_axis_tdata;
    wire m_axis_tvalid;
    reg m_axis_tready;
    wire m_axis_tlast;
    wire [3:0] m_axis_tkeep;

    // ========================================================
    // STATUS
    // ========================================================

    wire busy;
    wire done;
    wire error;

    // ========================================================
    // TEST CONTROL
    // ========================================================

    integer passed;
    integer failed;

    integer tile;
    integer word_index;
    integer timeout_count;

    reg [31:0] read_value;

    reg [31:0] expected_output;

    reg output_seen;

    // ========================================================
    // DUT
    // ========================================================

    accelerator_axi_top dut (

        .clk(clk),
        .rst(rst),

        // AXI4-Lite
        .s_axi_awaddr(s_axi_awaddr),
        .s_axi_awvalid(s_axi_awvalid),
        .s_axi_awready(s_axi_awready),

        .s_axi_wdata(s_axi_wdata),
        .s_axi_wstrb(s_axi_wstrb),
        .s_axi_wvalid(s_axi_wvalid),
        .s_axi_wready(s_axi_wready),

        .s_axi_bresp(s_axi_bresp),
        .s_axi_bvalid(s_axi_bvalid),
        .s_axi_bready(s_axi_bready),

        .s_axi_araddr(s_axi_araddr),
        .s_axi_arvalid(s_axi_arvalid),
        .s_axi_arready(s_axi_arready),

        .s_axi_rdata(s_axi_rdata),
        .s_axi_rresp(s_axi_rresp),
        .s_axi_rvalid(s_axi_rvalid),
        .s_axi_rready(s_axi_rready),

        // AXI4-Stream input
        .s_axis_tdata(s_axis_tdata),
        .s_axis_tvalid(s_axis_tvalid),
        .s_axis_tready(s_axis_tready),
        .s_axis_tlast(s_axis_tlast),

        // AXI4-Stream output
        .m_axis_tdata(m_axis_tdata),
        .m_axis_tvalid(m_axis_tvalid),
        .m_axis_tready(m_axis_tready),
        .m_axis_tlast(m_axis_tlast),
        .m_axis_tkeep(m_axis_tkeep),

        // Status
        .busy(busy),
        .done(done),
        .error(error)

    );

    // ========================================================
    // AXI4-LITE WRITE TASK
    // ========================================================

    task axi_write;

        input [7:0] address;
        input [31:0] data;

        reg aw_done;
        reg w_done;

        begin

            aw_done = 0;
            w_done = 0;

            @(negedge clk);

            s_axi_awaddr = address;
            s_axi_wdata = data;
            s_axi_wstrb = 4'b1111;

            s_axi_awvalid = 1;
            s_axi_wvalid = 1;

            while (!(aw_done && w_done)) begin

                @(posedge clk);

                if (s_axi_awvalid && s_axi_awready)
                    aw_done = 1;

                if (s_axi_wvalid && s_axi_wready)
                    w_done = 1;

                @(negedge clk);

                if (aw_done)
                    s_axi_awvalid = 0;

                if (w_done)
                    s_axi_wvalid = 0;

            end

            wait(s_axi_bvalid === 1'b1);

            @(posedge clk);

            if (s_axi_bresp !== 2'b00) begin

                $display(
                    "FAIL: AXI write response at address %h",
                    address
                );

                failed = failed + 1;

            end

            s_axi_awvalid = 0;
            s_axi_wvalid = 0;

            @(negedge clk);

        end

    endtask

    // ========================================================
    // AXI4-LITE READ TASK
    // ========================================================

    task axi_read;

        input [7:0] address;
        output [31:0] data;

        begin

            @(negedge clk);

            s_axi_araddr = address;
            s_axi_arvalid = 1;

            wait(s_axi_arready === 1'b1);

            @(posedge clk);

            @(negedge clk);

            s_axi_arvalid = 0;

            wait(s_axi_rvalid === 1'b1);

            data = s_axi_rdata;

            if (s_axi_rresp !== 2'b00) begin

                $display(
                    "FAIL: AXI read response at address %h",
                    address
                );

                failed = failed + 1;

            end

            @(posedge clk);

            @(negedge clk);

        end

    endtask

    // ========================================================
    // AXI4-STREAM INPUT TASK
    // ========================================================

    task send_axis_word;

        input [31:0] data;
        input last;

        integer wait_count;

        reg accepted;

        begin

            accepted = 0;
            wait_count = 0;

            @(negedge clk);

            s_axis_tdata = data;
            s_axis_tlast = last;
            s_axis_tvalid = 1;

            while (!accepted && wait_count < 500) begin

                @(posedge clk);

                if (s_axis_tvalid && s_axis_tready)
                    accepted = 1;

                wait_count = wait_count + 1;

            end

            @(negedge clk);

            s_axis_tvalid = 0;
            s_axis_tlast = 0;

            if (!accepted) begin

                $display(
                    "FAIL: AXI stream input timeout"
                );

                failed = failed + 1;

            end

        end

    endtask

    // ========================================================
    // MAIN TEST
    // ========================================================

    initial begin

        $dumpfile("build/implementation/axi_system.vcd");
        $dumpvars(0, accelerator_axi_system_tb);

        passed = 0;
        failed = 0;

        rst = 1;

        s_axi_awaddr = 0;
        s_axi_awvalid = 0;

        s_axi_wdata = 0;
        s_axi_wstrb = 0;
        s_axi_wvalid = 0;

        s_axi_bready = 1;

        s_axi_araddr = 0;
        s_axi_arvalid = 0;

        s_axi_rready = 1;

        s_axis_tdata = 0;
        s_axis_tvalid = 0;
        s_axis_tlast = 0;

        m_axis_tready = 0;

        expected_output = 32'h40404040;

        output_seen = 0;

        // ----------------------------------------------------
        // RESET
        // ----------------------------------------------------

        $display("");
        $display("==========================================");
        $display("FULL AXI ACCELERATOR SYSTEM TEST");
        $display("==========================================");

        repeat (5) @(posedge clk);

        @(negedge clk);
        rst = 0;

        repeat (5) @(posedge clk);

        if (busy === 0 && error === 0) begin

            $display("PASS: System reset");
            passed = passed + 1;

        end else begin

            $display("FAIL: System reset");
            failed = failed + 1;

        end

        // ----------------------------------------------------
        // CONFIGURATION THROUGH AXI4-LITE
        // ----------------------------------------------------

        $display("");
        $display("TEST 1: AXI4-Lite configuration");

        // Accumulator bank
        axi_write(8'h08, 32'd0);

        // Accumulator base address
        axi_write(8'h0C, 32'd0);

        // Number of K tiles
        axi_write(8'h10, 32'd16);

        // Bias configuration: four zero lanes
        axi_write(8'h20, 32'd0);
        axi_write(8'h24, 32'd0);
        axi_write(8'h28, 32'd0);
        axi_write(8'h2C, 32'd0);

        // Multiplier configuration: four lanes of 1
        axi_write(8'h30, 32'd1);
        axi_write(8'h34, 32'd1);
        axi_write(8'h38, 32'd1);
        axi_write(8'h3C, 32'd1);

        // Shift = 0, ReLU disabled
        axi_write(8'h40, 32'd0);

        $display("PASS: Configuration writes completed");
        passed = passed + 1;

        // ----------------------------------------------------
        // START ACCELERATOR
        // ----------------------------------------------------

        $display("");
        $display("TEST 2: Start accelerator");

        axi_write(8'h00, 32'd1);

        repeat (3) @(posedge clk);

        if (busy === 1'b1) begin

            $display("PASS: Accelerator entered busy state");
            passed = passed + 1;

        end else begin

            $display("FAIL: Accelerator did not enter busy state");
            failed = failed + 1;

        end

        // ----------------------------------------------------
        // STREAM 16 K TILES
        //
        // Each tile:
        //   Word 0: activation
        //   Word 1: weights [31:0]
        //   Word 2: weights [63:32]
        //   Word 3: weights [95:64]
        //   Word 4: weights [127:96]
        //
        // TLAST on final word of final tile.
        // ----------------------------------------------------

        $display("");
        $display("TEST 3: AXI4-Stream input");

        for (tile = 0; tile < 16; tile = tile + 1) begin

            send_axis_word(
                32'h01010101,
                1'b0
            );

            send_axis_word(
                32'h01010101,
                1'b0
            );

            send_axis_word(
                32'h01010101,
                1'b0
            );

            send_axis_word(
                32'h01010101,
                1'b0
            );

            send_axis_word(
                32'h01010101,
                (tile == 15)
            );

        end

        $display("PASS: All 16 K tiles transferred");
        passed = passed + 1;

        // ----------------------------------------------------
        // OUTPUT BACKPRESSURE
        // ----------------------------------------------------

        $display("");
        $display("TEST 4: AXI4-Stream output backpressure");

        timeout_count = 0;

        while (m_axis_tvalid !== 1'b1 &&
               timeout_count < 2000) begin

            @(posedge clk);

            timeout_count = timeout_count + 1;

        end

        if (m_axis_tvalid !== 1'b1) begin

            $display("FAIL: Output timeout");
            failed = failed + 1;

        end else begin

            $display("PASS: Output became valid");
            passed = passed + 1;

            if (m_axis_tdata === expected_output) begin

                $display(
                    "PASS: Output data = %h",
                    m_axis_tdata
                );

                passed = passed + 1;

            end else begin

                $display(
                    "FAIL: Expected %h, received %h",
                    expected_output,
                    m_axis_tdata
                );

                failed = failed + 1;

            end

            if (m_axis_tlast === 1'b1 &&
                m_axis_tkeep === 4'b1111) begin

                $display("PASS: TLAST and TKEEP");
                passed = passed + 1;

            end else begin

                $display("FAIL: TLAST or TKEEP");
                failed = failed + 1;

            end

            // Keep output stalled for five clock cycles.
            repeat (5) begin

                @(posedge clk);

                if (m_axis_tvalid !== 1'b1 ||
                    m_axis_tdata !== expected_output) begin

                    $display(
                        "FAIL: Output changed during backpressure"
                    );

                    failed = failed + 1;

                end

            end

            $display("PASS: Output remained stable during backpressure");
            passed = passed + 1;

            // Accept the output.
            @(negedge clk);

            m_axis_tready = 1;

            @(posedge clk);

            @(negedge clk);

            m_axis_tready = 0;

            if (m_axis_tvalid === 1'b0) begin

                $display("PASS: Output transfer completed");
                passed = passed + 1;

            end else begin

                $display("FAIL: Output valid did not clear");
                failed = failed + 1;

            end

        end

        // ----------------------------------------------------
        // STATUS REGISTER
        // ----------------------------------------------------

        $display("");
        $display("TEST 5: AXI4-Lite status");

        axi_read(8'h04, read_value);

        $display("STATUS REGISTER: %h", read_value);

        if (read_value[2] === 1'b0) begin

            $display("PASS: No accelerator error reported");
            passed = passed + 1;

        end else begin

            $display("FAIL: Accelerator error reported");
            failed = failed + 1;

        end

        if (error === 1'b0) begin

            $display("PASS: External error output is clear");
            passed = passed + 1;

        end else begin

            $display("FAIL: External error output asserted");
            failed = failed + 1;

        end

        // ----------------------------------------------------
        // FINAL SUMMARY
        // ----------------------------------------------------

        $display("");
        $display("==========================================");
        $display("AXI SYSTEM TEST SUMMARY");
        $display("==========================================");

        $display("Checks passed: %0d", passed);
        $display("Checks failed: %0d", failed);

        if (failed == 0) begin

            $display("");
            $display("RESULT: FULL AXI SYSTEM VERIFIED");

        end else begin

            $display("");
            $display("RESULT: AXI SYSTEM VERIFICATION FAILED");

        end

        $display("==========================================");

        #50;

        $finish;

    end

endmodule