`timescale 1ns/1ps

module weight_buffer_controller (

    input wire clk,
    input wire rst,

    input wire swap_req,
    input wire fill_complete,
    input wire compute_done,

    output reg active_bank,
    output wire fill_bank,

    output reg swap_ack,

    output reg [31:0] swap_count

);

    reg request_armed;
    reg request_pending;

    assign fill_bank = ~active_bank;

    always @(posedge clk) begin

        if (rst) begin

            active_bank <= 1'b0;
            swap_ack <= 1'b0;
            swap_count <= 32'd0;

            request_armed <= 1'b1;
            request_pending <= 1'b0;

        end else begin

            swap_ack <= 1'b0;

            // Rearm only after request goes LOW.
            if (!swap_req) begin

                request_armed <= 1'b1;

            end

            // Capture one request.
            if (swap_req && request_armed) begin

                request_armed <= 1'b0;
                request_pending <= 1'b1;

            end

            // Execute pending request when safe.
            if (
                (request_pending ||
                 (swap_req && request_armed))
                &&
                fill_complete &&
                compute_done
            ) begin

                active_bank <= ~active_bank;

                swap_ack <= 1'b1;

                swap_count <= swap_count + 1'b1;

                request_pending <= 1'b0;

            end

        end

    end

endmodule