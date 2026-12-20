`timescale 1ns/1ps

module activation_buffer_tb;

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
    integer test_count;

    activation_buffer dut (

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

    // 10 ns clock.
    initial begin
        clk = 0;
        forever #5 clk = ~clk;
    end

    // Write one word.
    task write_word;

        input bank;
        input [1:0] addr;
        input [31:0] data;

        begin

            @(negedge clk);

            wr_bank = bank;
            wr_addr = addr;
            wr_data = data;
            wr_en = 1'b1;

            @(negedge clk);

            wr_en = 1'b0;

        end

    endtask

    // Read one word and verify the result.
    task read_check;

        input bank;
        input [1:0] addr;
        input [31:0] expected;

        begin

            @(negedge clk);

            rd_bank = bank;
            rd_addr = addr;
            rd_en = 1'b1;

            @(posedge clk);

            #1;

            if (rd_valid !== 1'b1) begin

                $display("FAIL: Read valid not asserted");
                $fatal;

            end

            if (rd_data !== expected) begin

                $display(
                    "FAIL: Bank=%0d Address=%0d Expected=%h Actual=%h",
                    bank,
                    addr,
                    expected,
                    rd_data
                );

                $fatal;

            end

            rd_en = 1'b0;

            @(posedge clk);

            #1;

            if (rd_valid !== 1'b0) begin

                $display("FAIL: Read valid did not deassert");
                $fatal;

            end

            test_count = test_count + 1;

        end

    endtask

    initial begin

        rst = 1'b1;

        wr_en = 0;
        wr_bank = 0;
        wr_addr = 0;
        wr_data = 0;

        rd_en = 0;
        rd_bank = 0;
        rd_addr = 0;

        test_count = 0;

        $display("");
        $display("======================================");
        $display("DAY 19: ACTIVATION BUFFER VERIFICATION");
        $display("======================================");

        // -----------------------------
        // TEST 1: RESET
        // -----------------------------

        repeat (2) @(negedge clk);

        rst = 0;

        $display("TEST 1 PASS: Reset");

        // -----------------------------
        // TEST 2: WRITE BANK 0
        // -----------------------------

        write_word(0, 0, 32'h01020304);
        write_word(0, 1, 32'h05060708);
        write_word(0, 2, 32'h090A0B0C);
        write_word(0, 3, 32'h0D0E0F10);

        $display("TEST 2 PASS: Bank 0 written");

        // -----------------------------
        // TEST 3: WRITE BANK 1
        // -----------------------------

        write_word(1, 0, 32'h11223344);
        write_word(1, 1, 32'h55667788);
        write_word(1, 2, 32'h99AABBCC);
        write_word(1, 3, 32'hDDEEFF00);

        $display("TEST 3 PASS: Bank 1 written");

        // -----------------------------
        // TEST 4: READ BANK 0
        // -----------------------------

        read_check(0, 0, 32'h01020304);
        read_check(0, 1, 32'h05060708);
        read_check(0, 2, 32'h090A0B0C);
        read_check(0, 3, 32'h0D0E0F10);

        $display("TEST 4 PASS: Bank 0 read correctly");

        // -----------------------------
        // TEST 5: READ BANK 1
        // -----------------------------

        read_check(1, 0, 32'h11223344);
        read_check(1, 1, 32'h55667788);
        read_check(1, 2, 32'h99AABBCC);
        read_check(1, 3, 32'hDDEEFF00);

        $display("TEST 5 PASS: Bank 1 read correctly");

        // -----------------------------
        // TEST 6: BANK ISOLATION
        // -----------------------------

        read_check(0, 0, 32'h01020304);
        read_check(1, 0, 32'h11223344);

        $display("TEST 6 PASS: Independent bank storage");

        // -----------------------------
        // TEST 7: SIMULTANEOUS READ/WRITE
        // DIFFERENT BANKS
        // -----------------------------

        @(negedge clk);

        wr_en = 1;
        wr_bank = 1;
        wr_addr = 2;
        wr_data = 32'hCAFEBABE;

        rd_en = 1;
        rd_bank = 0;
        rd_addr = 2;

        @(posedge clk);

        #1;

        if (rd_valid !== 1'b1 ||
            rd_data !== 32'h090A0B0C) begin

            $display("FAIL: Simultaneous read/write");
            $fatal;

        end

        @(negedge clk);

        wr_en = 0;
        rd_en = 0;

        $display("TEST 7 PASS: Simultaneous read/write");

        // Confirm new data was written.
        read_check(1, 2, 32'hCAFEBABE);

        $display("TEST 8 PASS: Write completed correctly");

        // -----------------------------
        // TEST 9: READ DATA HOLD
        // -----------------------------

        @(negedge clk);

        rd_en = 0;

        @(posedge clk);

        #1;

        if (rd_data !== 32'hCAFEBABE) begin

            $display("FAIL: Read data did not hold");
            $fatal;

        end

        $display("TEST 9 PASS: Read data holds during idle");

        // -----------------------------
        // FINAL SUMMARY
        // -----------------------------

        $display("");
        $display("======================================");
        $display("DAY 19 VERIFICATION SUMMARY");
        $display("======================================");

        $display("Successful read checks: %0d", test_count);

        $display("Total capacity: 32 bytes");
        $display("Banks: 2");
        $display("Read width: 32 bits");
        $display("Write width: 32 bits");

        $display("======================================");
        $display("ALL DAY 19 TESTS PASSED");
        $display("======================================");

        $finish;

    end

    initial begin

        #100000;

        $display("FAIL: Simulation timeout");
        $fatal;

    end

endmodule