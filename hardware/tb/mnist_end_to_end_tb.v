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

    reg [31:0] first_activation_mem [0:3135];
    reg [31:0] first_weight_mem [0:12543];

    reg [127:0] first_bias_mem [0:15];
    reg [127:0] first_multiplier_mem [0:15];
    reg [23:0] first_shift_mem [0:15];

    reg [7:0] first_expected_byte_mem [0:63];
    reg [31:0] first_expected_mem [0:15];

    reg [127:0] second_weight_mem [0:15];
    reg [31:0] second_activation_mem [0:15];

    reg [31:0] second_expected_acc_mem [0:3];

    reg [127:0] second_bias_mem [0:0];
    reg [127:0] second_multiplier_mem [0:0];

    reg [23:0] second_shift_mem [0:0];
    reg [31:0] second_expected_mem [0:0];

    reg [31:0] hidden_words [0:15];
    reg signed [7:0] logits [0:9];

    integer image_index;
    integer expected_label;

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

    // -------------------------------------------------
    // START JOB
    // -------------------------------------------------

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

    // -------------------------------------------------
    // SUBMIT TILE
    // -------------------------------------------------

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

    // -------------------------------------------------
    // WAIT FOR COMPLETION
    // -------------------------------------------------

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

    // -------------------------------------------------
    // LOAD FIRST LAYER VECTORS
    // -------------------------------------------------

    task load_first_layer_vectors;
        begin
            $display("Loading first-layer vectors for image %0d...",
                     image_index);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/activations_image_%0d.hex",
                image_index);
            $readmemh(filename, first_activation_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/weights_image_%0d.hex",
                image_index);
            $readmemh(filename, first_weight_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/requant_bias.hex");
            $readmemh(filename, first_bias_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/requant_multiplier.hex");
            $readmemh(filename, first_multiplier_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/requant_shift.hex");
            $readmemh(filename, first_shift_mem);

            $sformat(filename,
                "hardware/test_vectors/mnist_first_layer/requant_expected.hex");
            $readmemh(filename, first_expected_byte_mem);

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

                $fatal(1, "First-layer vector loading failed");
            end

            $display("PASS: First-layer vectors loaded");
        end
    endtask

    // -------------------------------------------------
    // FIRST LAYER: 784 -> 64
    // -------------------------------------------------

    task execute_first_layer;
        begin
            $display("");
            $display("FIRST LAYER: 784 -> 64");

            for (group_idx = 0; group_idx < 16;
                 group_idx = group_idx + 1) begin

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
                        group_idx, expected_word, simd_results
                    );
                    failed = failed + 1;
                end
                else begin
                    $display(
                        "PASS: First-layer group %0d",
                        group_idx
                    );
                    passed = passed + 1;
                    hidden_words[group_idx] = simd_results;
                end
            end
        end
    endtask

    // -------------------------------------------------
    // SECOND LAYER: 64 -> 10
    // -------------------------------------------------

    task execute_second_layer;
        begin
            $display("");
            $display("SECOND LAYER: 64 -> 10");

            for (group_idx = 0; group_idx < 3;
                 group_idx = group_idx + 1) begin

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_weights.hex",
                    group_idx);
                $readmemh(filename, second_weight_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_activations.hex",
                    group_idx);
                $readmemh(filename, second_activation_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_expected_acc.hex",
                    group_idx);
                $readmemh(filename, second_expected_acc_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_bias.hex",
                    group_idx);
                $readmemh(filename, second_bias_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_multiplier.hex",
                    group_idx);
                $readmemh(filename, second_multiplier_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_shift.hex",
                    group_idx);
                $readmemh(filename, second_shift_mem);

                $sformat(filename,
                    "hardware/test_vectors/mnist_second_layer/group_%0d_expected_output.hex",
                    group_idx);
                $readmemh(filename, second_expected_mem);

                if ((^second_weight_mem[0] === 1'bx) ||
                    (^second_activation_mem[0] === 1'bx) ||
                    (^second_expected_acc_mem[0] === 1'bx) ||
                    (^second_bias_mem[0] === 1'bx) ||
                    (^second_multiplier_mem[0] === 1'bx) ||
                    (^second_shift_mem[0] === 1'bx) ||
                    (^second_expected_mem[0] === 1'bx)) begin

                    $fatal(1,
                        "Second-layer vector loading failed: group %0d",
                        group_idx);
                end

                bias_in = second_bias_mem[0];
                multiplier_in = second_multiplier_mem[0];
                shift_in = second_shift_mem[0];
                relu_enable = 4'b0000;

                start_job(group_idx * 4, 16);

                for (tile_idx = 0; tile_idx < 16;
                     tile_idx = tile_idx + 1) begin

                    tile_activation = hidden_words[tile_idx];

                    if (tile_activation !==
                        second_activation_mem[tile_idx]) begin

                        $display(
                            "FAIL: Hidden activation mismatch group=%0d tile=%0d expected=%h actual=%h",
                            group_idx,
                            tile_idx,
                            second_activation_mem[tile_idx],
                            tile_activation
                        );

                        failed = failed + 1;
                    end
                    else begin
                        passed = passed + 1;
                    end

                    submit_tile(
                        second_weight_mem[tile_idx],
                        tile_activation
                    );
                end

                finish_job();

                for (lane = 0; lane < 4;
                     lane = lane + 1) begin

                    if (accumulator_results[lane*32 +: 32] !==
                        second_expected_acc_mem[lane]) begin

                        $display(
                            "FAIL: Accumulator group=%0d lane=%0d expected=%h actual=%h",
                            group_idx,
                            lane,
                            second_expected_acc_mem[lane],
                            accumulator_results[lane*32 +: 32]
                        );

                        failed = failed + 1;
                    end
                    else begin
                        passed = passed + 1;
                    end
                end

                expected_word = second_expected_mem[0];

                if (simd_results !== expected_word) begin
                    $display(
                        "FAIL: SIMD group=%0d expected=%h actual=%h",
                        group_idx,
                        expected_word,
                        simd_results
                    );

                    failed = failed + 1;
                end
                else begin
                    $display(
                        "PASS: Second-layer group %0d",
                        group_idx
                    );

                    passed = passed + 1;
                end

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

    // -------------------------------------------------
    // CLASSIFICATION
    // -------------------------------------------------

    task calculate_prediction;
        begin
            prediction = 0;
            max_logit = $signed(logits[0]);

            $display("");
            $display("FINAL MNIST CLASSIFICATION");

            for (feature = 0; feature < 10;
                 feature = feature + 1) begin

                $display(
                    "Class %0d: %0d",
                    feature,
                    $signed(logits[feature])
                );

                if ($signed(logits[feature]) > max_logit) begin
                    max_logit = $signed(logits[feature]);
                    prediction = feature;
                end
            end

            $display("Predicted digit: %0d", prediction);
            $display("Expected digit:  %0d", expected_label);

            if (prediction == expected_label) begin
                $display("PASS: CLASSIFICATION CORRECT");
                passed = passed + 1;
            end
            else begin
                $display("FAIL: CLASSIFICATION INCORRECT");
                failed = failed + 1;
            end
        end
    endtask

    // -------------------------------------------------
    // MAIN
    // -------------------------------------------------

    initial begin

        passed = 0;
        failed = 0;

        image_index = 0;
        expected_label = -1;

        if (!$value$plusargs("IMAGE=%d", image_index))
            image_index = 0;

        if (!$value$plusargs("LABEL=%d", expected_label))
            $fatal(1, "Missing +LABEL=<expected_digit>");

        if (image_index < 0)
            $fatal(1, "Invalid image index");

        for (feature = 0; feature < 16;
             feature = feature + 1)
            hidden_words[feature] = 0;

        for (feature = 0; feature < 10;
             feature = feature + 1)
            logits[feature] = 0;

        $display("");
        $display("========================================");
        $display("END-TO-END MNIST HARDWARE INFERENCE");
        $display("Image index: %0d", image_index);
        $display("Expected label: %0d", expected_label);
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
        $display("Checks passed: %0d", passed);
        $display("Checks failed: %0d", failed);

        if (failed == 0)
            $display("RESULT: END-TO-END INFERENCE VERIFIED");
        else
            $display("RESULT: END-TO-END INFERENCE FAILED");

        $display("========================================");

        if (failed != 0)
            $fatal(1, "MNIST hardware verification failed");

        #20;
        $finish;
    end

    // -------------------------------------------------
    // TIMEOUT
    // -------------------------------------------------

    initial begin
        #100000000;
        $fatal(1, "END-TO-END SIMULATION TIMEOUT");
    end

endmodule