`timescale 1ns/1ps

module accumulator_buffer_tb;

    reg clk;
    reg rst;

    reg wr_en;
    reg wr_bank;
    reg [3:0] wr_addr;
    reg signed [31:0] wr_data;

    reg rd_en;
    reg rd_bank;
    reg [3:0] rd_addr;

    wire signed [31:0] rd_data;
    wire rd_valid;

    integer i;

    accumulator_buffer dut (

        .clk(clk),
        .rst(rst),

        .wr_en(wr_en),
        .wr_bank(wr_bank),
        .wr_addr(wr_addr),
        .wr_data(wr_data),

        .rd_en(rd_en),
        .rd_bank(rd_bank),
        .rd_addr(rd_addr),

        .rd_data(rd_data),
        .rd_valid(rd_valid)

    );

    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    task write_word;

        input bank;
        input [3:0] addr;
        input signed [31:0] data;

        begin

            @(negedge clk);

            wr_en = 1;
            wr_bank = bank;
            wr_addr = addr;
            wr_data = data;

            @(negedge clk);

            wr_en = 0;

        end

    endtask

    task read_word;

        input bank;
        input [3:0] addr;
        input signed [31:0] expected;

        begin

            @(negedge clk);

            rd_en = 1;
            rd_bank = bank;
            rd_addr = addr;

            @(posedge clk);

            #1;

            if (rd_valid !== 1'b1) begin
                $display("FAIL: rd_valid not asserted");
                $fatal;
            end

            if (rd_data !== expected) begin

                $display(
                    "FAIL: Bank=%b Addr=%d Expected=%0d Actual=%0d",
                    bank, addr, expected, rd_data
                );

                $fatal;

            end

            @(negedge clk);

            rd_en = 0;

        end

    endtask

    initial begin

        rst = 1;

        wr_en = 0;
        wr_bank = 0;
        wr_addr = 0;
        wr_data = 0;

        rd_en = 0;
        rd_bank = 0;
        rd_addr = 0;

        $display("");
        $display("======================================");
        $display("DAY 23: ACCUMULATOR PING-PONG BUFFER");
        $display("======================================");

        repeat (2) @(negedge clk);

        rst = 0;

        // TEST 1: WRITE ALL 16 BANK 0 ENTRIES

        for (i = 0; i < 16; i = i + 1)
            write_word(0, i, (i + 1) * 100);

        $display("TEST 1 PASS: All 16 Bank 0 entries written");

        // TEST 2: WRITE ALL 16 BANK 1 ENTRIES

        for (i = 0; i < 16; i = i + 1)
            write_word(1, i, -((i + 1) * 200));

        $display("TEST 2 PASS: All 16 Bank 1 entries written");

        // TEST 3: READ BANK 0

        for (i = 0; i < 16; i = i + 1)
            read_word(0, i, (i + 1) * 100);

        $display("TEST 3 PASS: All Bank 0 entries verified");

        // TEST 4: READ BANK 1

        for (i = 0; i < 16; i = i + 1)
            read_word(1, i, -((i + 1) * 200));

        $display("TEST 4 PASS: All Bank 1 entries verified");

        // TEST 5: SIGNED VALUE BOUNDARIES

        write_word(0, 0, -32'sd2147483647 - 1);
        write_word(0, 1,  32'sd2147483647);

        read_word(0, 0, -32'sd2147483647 - 1);
        read_word(0, 1,  32'sd2147483647);

        $display("TEST 5 PASS: INT32 boundary values");

        // TEST 6: BANK ISOLATION

        write_word(0, 5, 32'sd123456);
        write_word(1, 5, -32'sd654321);

        read_word(0, 5, 32'sd123456);
        read_word(1, 5, -32'sd654321);

        $display("TEST 6 PASS: Bank isolation");

        // TEST 7: SIMULTANEOUS DIFFERENT-BANK ACCESS

        @(negedge clk);

        wr_en = 1;
        wr_bank = 1;
        wr_addr = 3;
        wr_data = 32'sd777777;

        rd_en = 1;
        rd_bank = 0;
        rd_addr = 3;

        @(posedge clk);

        #1;

        if (rd_valid !== 1'b1 ||
            rd_data !== 32'sd400) begin

            $display("FAIL: Simultaneous read/write");
            $fatal;

        end

        @(negedge clk);

        wr_en = 0;
        rd_en = 0;

        read_word(1, 3, 32'sd777777);

        $display("TEST 7 PASS: Simultaneous different-bank access");

        // TEST 8: READ OUTPUT HOLD

        @(negedge clk);

        rd_en = 0;

        @(posedge clk);

        #1;

        if (rd_valid !== 1'b0 ||
            rd_data !== 32'sd777777) begin

            $display("FAIL: Output hold");
            $fatal;

        end

        $display("TEST 8 PASS: Output hold during idle");

        $display("");
        $display("======================================");
        $display("ALL DAY 23 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule