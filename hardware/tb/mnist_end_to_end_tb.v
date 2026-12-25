`timescale 1ns/1ps

module mnist_end_to_end_tb;

    reg clk = 0;
    reg rst = 1;

    reg start = 0;
    reg acc_bank = 0;
    reg [3:0] acc_base_addr = 0;
    reg [7:0] k_tiles_total = 0;

    reg tile_valid = 0;
    wire tile_ready;

    reg [127:0] tile_weights = 0;
    reg [31:0] tile_activation = 0;

    reg [127:0] bias_in = 0;
    reg [127:0] multiplier_in = 0;
    reg [23:0] shift_in = 0;
    reg [3:0] relu_enable = 0;

    wire busy;
    wire done;
    wire result_valid;
    wire error;

    wire [127:0] accumulator_results;
    wire [31:0] simd_results;

    // =================================================
    // FIRST-LAYER VECTORS
    // =================================================

    reg [31:0] first_activation_mem [0:3135];
    reg [31:0] first_weight_mem [0:12543];

    reg [127:0] first_bias_mem [0:15];
    reg [127:0] first_multiplier_mem [0:15];
    reg [23:0] first_shift_mem [0:15];

    reg [7:0] first_expected_byte_mem [0:63];
    reg [31:0] first_expected_mem [0:15];

    // =================================================
    // SECOND-LAYER VECTORS
    // =================================================

    reg [127:0] second_weight_mem [0:15];
    reg [31:0] second_activation_mem [0:15];

    reg [31:0] second_expected_acc_mem [0:3];

    reg [127:0] second_bias_mem [0:0];
    reg [127:0] second_multiplier_mem [0:0];

    reg [23:0] second_shift_mem [0:0];
    reg [31:0] second_expected_mem [0:0];

    // =================================================
    // HIDDEN LAYER BUFFER
    // =================================================

    // 64 INT8 activations stored as 16 packed words.
    reg [31:0] hidden_words [0:15];

    // Final ten INT8 logits.
    reg signed [7:0] logits [0:9];

    integer group_idx;
    integer tile_idx;
    integer lane;
    integer feature;

    integer passed;
    integer failed;

    integer prediction;
    integer max_logit;

    reg [31:0] expected_word;
    reg [8*256-1:0] filename;

    // =================================================
    // DUT
    // =================================================

    accelerator_streaming_simd_top dut (

        .clk(clk),
        .rst(rst),

        .start(start),
        .acc_bank(acc_bank),
        .acc_base_addr(acc_base_addr),
        .k_tiles_total(k_tiles_total),

        .tile_valid(tile_valid),
        .tile_ready(tile_ready),

        .tile_weights(tile_weights),
        .tile_activation(tile_activation),

        .bias_in(bias_in),
        .multiplier_in(multiplier_in),
        .shift_in(shift_in),
        .relu_enable(relu_enable),

        .busy(busy),
        .done(done),
        .result_valid(result_valid),
        .error(error),

        .accumulator_results(accumulator_results),
        .simd_results(simd_results)

    );

    always #5 clk = ~clk;

    // =================================================
    // START JOB
    // =================================================

    task start_job;

        input integer base;
        input integer tiles;

        begin

            acc_bank = 0;
            acc_base_addr = base;
            k_tiles_total = tiles;

            @(negedge clk);
            start = 1;

            @(negedge clk);
            start = 0;

            wait(tile_ready);

        end

    endtask

    // =================================================
    // SUBMIT TILE
    // =================================================

    task submit_tile;

        input [127:0] weights;
        input [31:0] activation;

        begin

            wait(tile_ready);

            @(negedge clk);

            tile_weights = weights;
            tile_activation = activation;
            tile_valid = 1;

            @(negedge clk);

            tile_valid = 0;

        end

    endtask

    // =================================================
    // WAIT FOR COMPLETION
    // =================================================

    task finish_job;

        begin

            wait(done);
            #1;

            if (error) begin

                $display("FAIL: Hardware error asserted");
                failed = failed + 1;

            end

            if ((^accumulator_results === 1'bx) ||
                (^simd_results === 1'bx)) begin

                $display("FAIL: Unknown hardware output");
                failed = failed + 1;

            end

        end

    endtask

    // =================================================
    // LOAD FIRST-LAYER VECTORS
    // =================================================

    task load_first_layer_vectors;

        begin

            $display("Loading first-layer vectors...");

            $readmemh(
                "hardware/test_vectors/mnist_first_layer/activations_image_0.hex",
                first_activation_mem
            );

            $readmemh(
                "hardware/test_vectors/mnist_first_layer/weights_image_0.hex",
                first_weight_mem
            );

            $readmemh(
                "hardware/test_vectors/mnist_first_layer/requant_bias.hex",
                first_bias_mem
            );

            $readmemh(
                "hardware/test_vectors/mnist_first_layer/requant_multiplier.hex",
                first_multiplier_mem
            );

            $readmemh(
                "hardware/test_vectors/mnist_first_layer/requant_shift.hex",
                first_shift_mem
            );

            // Load 64 individual INT8 expected values.
            $readmemh(
                "hardware/test_vectors/mnist_first_layer/requant_expected.hex",
                first_expected_byte_mem
            );

            // Pack four INT8 values into each 32-bit word.
            // Lane 0 occupies bits [7:0].

            for (feature = 0; feature < 16;
                 feature = feature + 1) begin

                first_expected_mem[feature] = {

                    first_expected_byte_mem[feature*4 + 3],
                    first_expected_byte_mem[feature*4 + 2],
                    first_expected_byte_mem[feature*4 + 1],
                    first_expected_byte_mem[feature*4]

                };

            end

            if ((^first_activation_mem[0] === 1'bx) ||
                (^first_weight_mem[0] === 1'bx) ||
                (^first_bias_mem[0] === 1'bx) ||
                (^first_multiplier_mem[0] === 1'bx) ||
                (^first_shift_mem[0] === 1'bx) ||
                (^first_expected_mem[0] === 1'bx) ||
                (^first_expected_byte_mem[63] === 1'bx)) begin

                $display("FATAL: First-layer vector loading failed");
                $finish;

            end

            $display(
                "Expected packed group 0 = %h",
                first_expected_mem[0]
            );

            $display("PASS: First-layer vectors loaded");

        end

    endtask

    // =================================================
    // FIRST LAYER: 784 -> 64
    // =================================================

    task execute_first_layer;

        begin

            $display("");
            $display("========================================");
            $display("FIRST LAYER: 784 -> 64");
            $display("========================================");

            for (group_idx = 0; group_idx < 16;
                 group_idx = group_idx + 1) begin

                $display(
                    "Processing first-layer group %0d / 16",
                    group_idx + 1
                );

                bias_in = first_bias_mem[group_idx];

                multiplier_in = first_multiplier_mem[group_idx];

                shift_in = first_shift_mem[group_idx];

                relu_enable = 4'b1111;

                start_job(0, 196);

                for (tile_idx = 0; tile_idx < 196;
                     tile_idx = tile_idx + 1) begin

                    submit_tile(

                        {

                            first_weight_mem[
                                (group_idx*196 + tile_idx)*4 + 3
                            ],

                            first_weight_mem[
                                (group_idx*196 + tile_idx)*4 + 2
                            ],

                            first_weight_mem[
                                (group_idx*196 + tile_idx)*4 + 1
                            ],

                            first_weight_mem[
                                (group_idx*196 + tile_idx)*4
                            ]

                        },

                        first_activation_mem[
                            group_idx*196 + tile_idx
                        ]

                    );

                end

                finish_job();

                expected_word = first_expected_mem[group_idx];

                if (simd_results !== expected_word) begin

                    $display(
                        "FAIL: First-layer group %0d expected=%h actual=%h",
                        group_idx,
                        expected_word,
                        simd_results
                    );

                    failed = failed + 1;

                end

                else begin

                    $display(
                        "PASS: First-layer group %0d output=%h",
                        group_idx,
                        simd_results
                    );

                    passed = passed + 1;

                    hidden_words[group_idx] = simd_results;

                end

            end

            $display("----------------------------------------");
            $display("FIRST-LAYER HIDDEN BUFFER");

            for (feature = 0; feature < 16;
                 feature = feature + 1) begin

                $display(
                    "hidden_words[%0d] = %h",
                    feature,
                    hidden_words[feature]
                );

            end

        end

    endtask

    // =================================================
    // SECOND LAYER: 64 -> 10
    // =================================================

    task execute_second_layer;

        begin

            $display("");
            $display("========================================");
            $display("SECOND LAYER: 64 -> 10");
            $display("========================================");

            for (group_idx = 0; group_idx < 3;
                 group_idx = group_idx + 1) begin

                $display(
                    "Processing second-layer group %0d / 3",
                    group_idx + 1
                );

                // -------------------------------------
                // Load weights
                // -------------------------------------

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_weights.hex",
                    group_idx
                );

                $readmemh(filename, second_weight_mem);

                // -------------------------------------
                // Load Python reference activations
                // -------------------------------------

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_activations.hex",
                    group_idx
                );

                $readmemh(filename, second_activation_mem);

                // -------------------------------------
                // Load expected accumulators
                // -------------------------------------

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_expected_acc.hex",
                    group_idx
                );

                $readmemh(filename, second_expected_acc_mem);

                // -------------------------------------
                // Load SIMD configuration
                // -------------------------------------

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_bias.hex",
                    group_idx
                );

                $readmemh(filename, second_bias_mem);

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_multiplier.hex",
                    group_idx
                );

                $readmemh(filename, second_multiplier_mem);

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_shift.hex",
                    group_idx
                );

                $readmemh(filename, second_shift_mem);

                $sformat(
                    filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_expected_output.hex",
                    group_idx
                );

                $readmemh(filename, second_expected_mem);

                if ((^second_weight_mem[0] === 1'bx) ||
                    (^second_activation_mem[0] === 1'bx) ||
                    (^second_expected_acc_mem[0] === 1'bx) ||
                    (^second_bias_mem[0] === 1'bx) ||
                    (^second_multiplier_mem[0] === 1'bx) ||
                    (^second_shift_mem[0] === 1'bx) ||
                    (^second_expected_mem[0] === 1'bx)) begin

                    $display(
                        "FATAL: Second-layer group %0d vector loading failed",
                        group_idx
                    );

                    $finish;

                end

                bias_in = second_bias_mem[0];

                multiplier_in = second_multiplier_mem[0];

                shift_in = second_shift_mem[0];

                relu_enable = 4'b0000;

                start_job(group_idx * 4, 16);

                for (tile_idx = 0; tile_idx < 16;
                     tile_idx = tile_idx + 1) begin

                    // Use hardware-generated hidden activation.
                    tile_activation = hidden_words[tile_idx];

                    // Verify against Python reference.
                    if (tile_activation !==
                        second_activation_mem[tile_idx]) begin

                        $display(
                            "ACTIVATION MISMATCH: group=%0d tile=%0d expected=%h actual=%h",
                            group_idx,
                            tile_idx,
                            second_activation_mem[tile_idx],
                            tile_activation
                        );

                        failed = failed + 1;

                    end

                    submit_tile(
                        second_weight_mem[tile_idx],
                        tile_activation
                    );

                end

                finish_job();

                // -------------------------------------
                // Compare raw INT32 accumulators
                // -------------------------------------

                for (lane = 0; lane < 4;
                     lane = lane + 1) begin

                    if (accumulator_results[lane*32 +: 32] !==
                        second_expected_acc_mem[lane]) begin

                        $display(
                            "ACCUMULATOR MISMATCH: group=%0d lane=%0d expected=%h actual=%h",
                            group_idx,
                            lane,
                            second_expected_acc_mem[lane],
                            accumulator_results[lane*32 +: 32]
                        );

                        failed = failed + 1;

                    end

                    else begin

                        $display(
                            "PASS: Raw accumulator group=%0d lane=%0d",
                            group_idx,
                            lane
                        );

                        passed = passed + 1;

                    end

                end

                // -------------------------------------
                // Compare SIMD output
                // -------------------------------------

                expected_word = second_expected_mem[0];

                if (simd_results !== expected_word) begin

                    $display(
                        "SIMD MISMATCH: group=%0d expected=%h actual=%h",
                        group_idx,
                        expected_word,
                        simd_results
                    );

                    failed = failed + 1;

                end

                else begin

                    $display(
                        "PASS: Second-layer group %0d output=%h",
                        group_idx,
                        simd_results
                    );

                    passed = passed + 1;

                end

                // -------------------------------------
                // Capture final logits
                // -------------------------------------

                for (lane = 0; lane < 4;
                     lane = lane + 1) begin

                    if ((group_idx*4 + lane) < 10) begin

                        logits[group_idx*4 + lane] =
                            $signed(simd_results[lane*8 +: 8]);

                    end

                end

            end

        end

    endtask

    // =================================================
    // FINAL CLASSIFICATION
    // =================================================

    task calculate_prediction;

        begin

            prediction = 0;

            max_logit = $signed(logits[0]);

            $display("");
            $display("========================================");
            $display("FINAL MNIST CLASSIFICATION");
            $display("========================================");

            for (feature = 0; feature < 10;
                 feature = feature + 1) begin

                $display(
                    "Class %0d : %0d",
                    feature,
                    $signed(logits[feature])
                );

                if ($signed(logits[feature]) > max_logit) begin

                    max_logit = $signed(logits[feature]);

                    prediction = feature;

                end

            end

            $display("----------------------------------------");

            $display("Predicted digit: %0d", prediction);

            $display("Expected digit:  7");

            if (prediction == 7) begin

                $display("PASS: MNIST CLASSIFICATION CORRECT");

                passed = passed + 1;

            end

            else begin

                $display("FAIL: MNIST CLASSIFICATION INCORRECT");

                failed = failed + 1;

            end

        end

    endtask

    // =================================================
    // MAIN
    // =================================================

    initial begin

        passed = 0;
        failed = 0;

        for (feature = 0; feature < 16;
             feature = feature + 1)

            hidden_words[feature] = 0;

        for (feature = 0; feature < 10;
             feature = feature + 1)

            logits[feature] = 0;

        $display("");
        $display("========================================");
        $display("END-TO-END MNIST HARDWARE INFERENCE");
        $display("========================================");

        repeat (5) @(negedge clk);

        rst = 0;

        load_first_layer_vectors();

        execute_first_layer();

        execute_second_layer();

        calculate_prediction();

        $display("");
        $display("========================================");
        $display("END-TO-END TEST SUMMARY");
        $display("========================================");

        $display("Checks passed: %0d", passed);

        $display("Checks failed: %0d", failed);

        if (failed == 0)

            $display("RESULT: END-TO-END INFERENCE VERIFIED");

        else

            $display("RESULT: END-TO-END INFERENCE FAILED");

        $display("========================================");

        #20;

        $finish;

    end

    // =================================================
    // TIMEOUT
    // =================================================

    initial begin

        #100000000;

        $display("FATAL: END-TO-END SIMULATION TIMEOUT");

        $finish;

    end

endmodule