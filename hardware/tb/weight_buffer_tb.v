`timescale 1ns/1ps

module weight_buffer_tb;

    reg clk;
    reg rst;

    reg wr_en;
    reg wr_bank;
    reg [1:0] wr_addr;
    reg [31:0] wr_data;

    reg rd_en;
    reg rd_bank;
    reg [1:0] rd_addr;

    wire [31:0] rd_data;
    wire rd_valid;

    integer i;

    weight_buffer dut (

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

    // 10 ns clock
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    task write_word;

        input bank;
        input [1:0] addr;
        input [31:0] data;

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
        input [1:0] addr;
        input [31:0] expected;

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
                    "FAIL: Bank=%b Addr=%d Expected=%h Actual=%h",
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
        $display("DAY 21: WEIGHT BUFFER");
        $display("======================================");

        repeat (2) @(negedge clk);

        rst = 0;

        // --------------------------------
        // TEST 1: WRITE BANK 0
        // --------------------------------

        write_word(0, 0, 32'h01020304);
        write_word(0, 1, 32'h05060708);
        write_word(0, 2, 32'h090A0B0C);
        write_word(0, 3, 32'h0D0E0F10);

        $display("TEST 1 PASS: Bank 0 written");

        // --------------------------------
        // TEST 2: WRITE BANK 1
        // --------------------------------

        write_word(1, 0, 32'h11223344);
        write_word(1, 1, 32'h55667788);
        write_word(1, 2, 32'h99AABBCC);
        write_word(1, 3, 32'hDDEEFF00);

        $display("TEST 2 PASS: Bank 1 written");

        // --------------------------------
        // TEST 3: READ BANK 0
        // --------------------------------

        read_word(0, 0, 32'h01020304);
        read_word(0, 1, 32'h05060708);
        read_word(0, 2, 32'h090A0B0C);
        read_word(0, 3, 32'h0D0E0F10);

        $display("TEST 3 PASS: Bank 0 readback");

        // --------------------------------
        // TEST 4: READ BANK 1
        // --------------------------------

        read_word(1, 0, 32'h11223344);
        read_word(1, 1, 32'h55667788);
        read_word(1, 2, 32'h99AABBCC);
        read_word(1, 3, 32'hDDEEFF00);

        $display("TEST 4 PASS: Bank 1 readback");

        // --------------------------------
        // TEST 5: BANK ISOLATION
        // --------------------------------

        read_word(0, 0, 32'h01020304);
        read_word(1, 0, 32'h11223344);

        $display("TEST 5 PASS: Bank isolation");

        // --------------------------------
        // TEST 6: SIMULTANEOUS READ/WRITE
        // --------------------------------

        @(negedge clk);

        rd_en = 1;
        rd_bank = 0;
        rd_addr = 1;

        wr_en = 1;
        wr_bank = 1;
        wr_addr = 1;
        wr_data = 32'hA1B2C3D4;

        @(posedge clk);

        #1;

        if (rd_valid !== 1'b1 ||
            rd_data !== 32'h05060708) begin

            $display("FAIL: Simultaneous read/write");
            $fatal;

        end

        @(negedge clk);

        rd_en = 0;
        wr_en = 0;

        $display("TEST 6 PASS: Simultaneous different-bank access");

        // --------------------------------
        // TEST 7: VERIFY WRITE
        // --------------------------------

        read_word(1, 1, 32'hA1B2C3D4);

        $display("TEST 7 PASS: Simultaneous write completed");

        // --------------------------------
        // TEST 8: OUTPUT HOLD
        // --------------------------------

        @(negedge clk);

        rd_en = 0;

        @(posedge clk);

        #1;

        if (rd_valid !== 1'b0) begin
            $display("FAIL: rd_valid should be low");
            $fatal;
        end

        if (rd_data !== 32'hA1B2C3D4) begin
            $display("FAIL: Read data did not hold");
            $fatal;
        end

        $display("TEST 8 PASS: Output hold during idle");

        // --------------------------------
        // SUMMARY
        // --------------------------------

        $display("");
        $display("======================================");
        $display("ALL DAY 21 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule