`timescale 1ns/1ps

module accumulator_buffer_controller (

    input wire clk,
    input wire rst,

    input wire swap_req,
    input wire write_complete,
    input wire drain_complete,

    output reg compute_bank,
    output wire drain_bank,

    output reg swap_ack,
    output reg [31:0] swap_count

);

    reg request_armed;
    reg request_pending;

    assign drain_bank = ~compute_bank;

    always @(posedge clk) begin

        if (rst) begin

            compute_bank <= 1'b0;

            swap_ack <= 1'b0;
            swap_count <= 32'd0;

            request_armed <= 1'b1;
            request_pending <= 1'b0;

        end else begin

            swap_ack <= 1'b0;

            // Rearm after request goes LOW.
            if (!swap_req)
                request_armed <= 1'b1;

            // Capture one request.
            if (swap_req && request_armed) begin

                request_armed <= 1'b0;
                request_pending <= 1'b1;

            end

            // Execute pending request at a safe boundary.
            if (
                (request_pending ||
                 (swap_req && request_armed))
                &&
                write_complete &&
                drain_complete
            ) begin

                compute_bank <= ~compute_bank;

                swap_ack <= 1'b1;

                swap_count <= swap_count + 1'b1;

                request_pending <= 1'b0;

            end

        end

    end

endmodule