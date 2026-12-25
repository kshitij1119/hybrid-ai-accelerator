`timescale 1ns/1ps

module mnist_first_layer_tb;

    reg clk = 0;
    reg rst = 1;

    reg start = 0;
    reg bank = 0;
    reg [3:0] base_addr = 0;
    reg [7:0] k_tiles_total = 196;

    reg tile_valid = 0;
    wire tile_ready;

    reg [127:0] tile_weights = 0;
    reg [31:0] tile_activation = 0;

    wire busy;
    wire done;
    wire error;
    wire [127:0] final_results;

    integer group_idx;
    integer tile_idx;
    integer lane;
    integer global_tile;
    integer weight_base;
    integer passed;
    integer failed;

    reg signed [31:0] actual_value;
    reg signed [31:0] expected_value;

    reg [31:0] activation_mem [0:3135];
    reg [31:0] weight_mem [0:12543];

    reg [127:0] bias_mem [0:15];
    reg [31:0] reference_mem [0:63];

    always #5 clk = ~clk;

    k_tile_accumulator_controller dut (
        .clk(clk),
        .rst(rst),

        .start(start),
        .bank(bank),
        .base_addr(base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),

        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .busy(busy),
        .done(done),
        .error(error),

        .final_results(final_results)
    );

    task send_tile;
        input integer tile_number;
        begin
            @(negedge clk);

            while (!tile_ready)
                @(negedge clk);

            weight_base = tile_number * 4;

            tile_activation = activation_mem[tile_number];

            tile_weights = {
                weight_mem[weight_base + 3],
                weight_mem[weight_base + 2],
                weight_mem[weight_base + 1],
                weight_mem[weight_base]
            };

            tile_valid = 1;

            @(negedge clk);
            tile_valid = 0;
        end
    endtask

    task start_group;
        begin
            @(negedge clk);

            start = 1;

            @(negedge clk);

            start = 0;

            while (!tile_ready)
                @(negedge clk);
        end
    endtask

    initial begin

        $display("========================================");
        $display("MNIST FIRST LAYER HARDWARE EXECUTION");
        $display("========================================");

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/activations_image_0.hex",
            activation_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/weights_image_0.hex",
            weight_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/biases_image_0.hex",
            bias_mem
        );

        $readmemh(
            "hardware/test_vectors/mnist_first_layer/reference_image_0.hex",
            reference_mem
        );

        passed = 0;
        failed = 0;

        repeat (5) @(negedge clk);

        rst = 0;

        for (group_idx = 0; group_idx < 16;
             group_idx = group_idx + 1) begin

            $display("");
            $display("Processing output group %0d / 16",
                     group_idx + 1);

            start_group();

            for (tile_idx = 0; tile_idx < 196;
                 tile_idx = tile_idx + 1) begin

                global_tile = group_idx * 196 + tile_idx;

                send_tile(global_tile);

            end

            wait(done == 1'b1);
            #1;

            if (error) begin
                $display("FAIL: Controller error in group %0d",
                         group_idx);
                failed = failed + 4;
            end

            else begin

                for (lane = 0; lane < 4;
                     lane = lane + 1) begin

                    actual_value =
                        $signed(final_results[lane*32 +: 32]) +
                        $signed(bias_mem[group_idx][lane*32 +: 32]);

                    expected_value =
                        $signed(reference_mem[group_idx*4 + lane]);

                    if (actual_value === expected_value) begin

                        $display(
                            "PASS: Neuron %0d | Result = %0d",
                            group_idx*4 + lane,
                            actual_value
                        );

                        passed = passed + 1;

                    end

                    else begin

                        $display(
                            "FAIL: Neuron %0d | Hardware = %0d | Expected = %0d",
                            group_idx*4 + lane,
                            actual_value,
                            expected_value
                        );

                        failed = failed + 1;

                    end

                end

            end

        end

        $display("");
        $display("========================================");
        $display("FIRST LAYER EXECUTION SUMMARY");
        $display("========================================");

        $display("Output neurons checked: 64");
        $display("Passed:                 %0d", passed);
        $display("Failed:                 %0d", failed);

        if (passed == 64 && failed == 0)
            $display("RESULT: FIRST LAYER VERIFIED");
        else
            $display("RESULT: FIRST LAYER FAILED");

        $display("========================================");

        $finish;

    end

    initial begin
        #100000000;

        $display("FAIL: Simulation timeout");
        $finish;
    end

endmodule