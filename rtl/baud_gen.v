`timescale 1ns / 1ps

// Produces a single-cycle 'tick16' pulse every `div` clock cycles.
// div = clk_freq / (baud_rate * 16). Both uart_tx and uart_rx run off
// this 16x-oversample tick: TX advances one bit every 16 ticks, RX uses
// it to locate the start-bit edge and sample each bit at its midpoint.
module baud_gen (
    input             clk,
    input             rst,
    input      [15:0] div,
    output reg        tick16
);
    reg [15:0] cnt;

    always @(posedge clk) begin
        if (rst) begin
            cnt    <= 16'd0;
            tick16 <= 1'b0;
        end else if (cnt == div - 16'd1) begin
            cnt    <= 16'd0;
            tick16 <= 1'b1;
        end else begin
            cnt    <= cnt + 16'd1;
            tick16 <= 1'b0;
        end
    end
endmodule
