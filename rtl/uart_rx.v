`timescale 1ns / 1ps

// UART receiver: locates the start-bit edge, confirms it at mid-bit
// (glitch rejection), then samples 8 data bits (LSB first) and the
// stop bit at the midpoint of each subsequent bit period.
module uart_rx (
    input             clk,
    input             rst,
    input             tick16,
    input             rx,
    output reg [7:0]  rx_data,
    output reg        rx_valid,     // 1-cycle pulse: rx_data is ready
    output reg        framing_err   // 1-cycle pulse: stop bit wasn't 1
);
    localparam IDLE  = 2'd0;
    localparam START = 2'd1;
    localparam DATA  = 2'd2;
    localparam STOP  = 2'd3;

    reg [1:0] state;
    reg [3:0] tick_cnt;
    reg [2:0] bit_idx;
    reg [7:0] shift_reg;

    always @(posedge clk) begin
        if (rst) begin
            state       <= IDLE;
            tick_cnt    <= 4'd0;
            bit_idx     <= 3'd0;
            shift_reg   <= 8'd0;
            rx_data     <= 8'd0;
            rx_valid    <= 1'b0;
            framing_err <= 1'b0;
        end else begin
            rx_valid    <= 1'b0;
            framing_err <= 1'b0;

            case (state)
                IDLE: begin
                    tick_cnt <= 4'd0;
                    if (~rx)
                        state <= START; // candidate start-bit edge
                end
                START: begin
                    if (tick16) begin
                        if (tick_cnt == 4'd7) begin
                            // mid-bit: confirm still low, else it was a glitch
                            tick_cnt <= 4'd0;
                            bit_idx  <= 3'd0;
                            state    <= rx ? IDLE : DATA;
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end
                DATA: begin
                    if (tick16) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt  <= 4'd0;
                            shift_reg <= {rx, shift_reg[7:1]}; // sample mid-bit
                            if (bit_idx == 3'd7)
                                state <= STOP;
                            else
                                bit_idx <= bit_idx + 3'd1;
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end
                STOP: begin
                    if (tick16) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt    <= 4'd0;
                            rx_data     <= shift_reg;
                            rx_valid    <= 1'b1;
                            framing_err <= ~rx;
                            state       <= IDLE;
                        end else begin
                            tick_cnt <= tick_cnt + 4'd1;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
