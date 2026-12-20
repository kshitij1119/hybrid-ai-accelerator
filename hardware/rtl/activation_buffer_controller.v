`timescale 1ns/1ps

module activation_buffer_controller (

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

    // Fill bank is always the opposite of active bank.
    assign fill_bank = ~active_bank;

    always @(posedge clk) begin

        if (rst) begin

            // Initial ownership.
            active_bank <= 1'b0;

            swap_ack <= 1'b0;

            swap_count <= 32'd0;

        end else begin

            // Default: acknowledgement is a pulse.
            swap_ack <= 1'b0;

            // Swap only at a safe boundary.
            if (swap_req && fill_complete && compute_done) begin

                active_bank <= ~active_bank;

                swap_ack <= 1'b1;

                swap_count <= swap_count + 1'b1;

            end

        end

    end

endmodule