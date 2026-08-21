`timescale 1ns / 1ps

// UART transmitter: 1 start bit, 8 data bits (LSB first), 1 stop bit.
// Advances one bit every 16 tick16 pulses (paired with baud_gen).
module uart_tx (
    input        clk,
    input        rst,
    input        tick16,
    input        tx_start,   // 1-cycle pulse: latch tx_data and begin sending
    input  [7:0] tx_data,
    output reg   tx,
    output reg   tx_busy
);
    localparam IDLE  = 2'd0;
    localparam START = 2'd1;
    localparam DATA  = 2'd2;
    localparam STOP  = 2'd3;

    reg [1:0] state;
    reg [3:0] tick_cnt;   // counts tick16 pulses 0..15 within one bit period
    reg [2:0] bit_idx;
    reg [7:0] shift_reg;

    wire bit_done = tick16 && (tick_cnt == 4'd15);

    always @(posedge clk) begin
        if (rst) begin
            state    <= IDLE;
            tx       <= 1'b1;
            tx_busy  <= 1'b0;
            tick_cnt <= 4'd0;
            bit_idx  <= 3'd0;
            shift_reg <= 8'd0;
        end else begin
            case (state)
                IDLE: begin
                    tx       <= 1'b1;
                    tick_cnt <= 4'd0;
                    if (tx_start) begin
                        shift_reg <= tx_data;
                        tx_busy   <= 1'b1;
                        state     <= START;
                    end else begin
                        tx_busy <= 1'b0;
                    end
                end
                START: begin
                    tx <= 1'b0;
                    if (tick16)
                        tick_cnt <= tick_cnt + 4'd1;
                    if (bit_done) begin
                        tick_cnt <= 4'd0;
                        bit_idx  <= 3'd0;
                        state    <= DATA;
                    end
                end
                DATA: begin
                    tx <= shift_reg[0];
                    if (tick16)
                        tick_cnt <= tick_cnt + 4'd1;
                    if (bit_done) begin
                        tick_cnt  <= 4'd0;
                        shift_reg <= shift_reg >> 1;
                        if (bit_idx == 3'd7)
                            state <= STOP;
                        else
                            bit_idx <= bit_idx + 3'd1;
                    end
                end
                STOP: begin
                    tx <= 1'b1;
                    if (tick16)
                        tick_cnt <= tick_cnt + 4'd1;
                    if (bit_done) begin
                        tick_cnt <= 4'd0;
                        tx_busy  <= 1'b0;
                        state    <= IDLE;
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
