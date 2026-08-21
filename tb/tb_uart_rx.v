`timescale 1ns / 1ps

module tb_uart_rx;
    reg clk = 0;
    reg rst;
    reg tick16;
    reg rx;
    wire [7:0] rx_data;
    wire rx_valid;
    wire framing_err;

    integer errors = 0;
    integer checks = 0;
    integer i;
    reg [7:0] bad_frame_data;

    uart_rx dut (
        .clk(clk), .rst(rst), .tick16(tick16), .rx(rx),
        .rx_data(rx_data), .rx_valid(rx_valid), .framing_err(framing_err)
    );

    always #5 clk = ~clk;

    reg [1:0] tdiv;
    always @(posedge clk) begin
        if (rst) begin
            tdiv <= 2'd0;
            tick16 <= 1'b0;
        end else if (tdiv == 2'd3) begin
            tdiv <= 2'd0;
            tick16 <= 1'b1;
        end else begin
            tdiv <= tdiv + 2'd1;
            tick16 <= 1'b0;
        end
    end

    // framing_err/rx_valid are 1-cycle pulses; latch them so a check that
    // lands a cycle or two late doesn't miss the event (this is exactly
    // how firmware would read a sticky status bit off a real UART).
    reg framing_err_latched;
    always @(posedge clk) if (framing_err) framing_err_latched <= 1'b1;

    task check(input [31:0] actual, input [31:0] expected, input [127:0] name);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL [%0s] got=%h expected=%h", name, actual, expected);
            end
        end
    endtask

    task drive_bit(input b);
        begin
            rx = b;
            repeat (16) @(posedge tick16);
        end
    endtask

    // sends one full UART frame: start(0) + 8 data bits LSB-first + stop(1)
    task send_frame(input [7:0] data);
        integer j;
        begin
            drive_bit(1'b0); // start
            for (j = 0; j < 8; j = j + 1)
                drive_bit(data[j]);
            drive_bit(1'b1); // stop
        end
    endtask

    initial begin
        rst = 1; rx = 1'b1;
        repeat (4) @(posedge clk);
        rst = 0;
        repeat (4) @(posedge clk);
        framing_err_latched = 1'b0;

        // normal frame: 0x5A
        send_frame(8'h5A);
        // rx_valid pulses the cycle the stop bit's mid-sample completes;
        // give it a couple of clk edges to land, then check.
        repeat (2) @(posedge clk);
        #1;
        check(rx_data, 8'h5A, "rx_data_matches_tx_byte");

        rx = 1'b1; // idle
        repeat (8) @(posedge clk);

        // second frame back-to-back: 0xC3
        send_frame(8'hC3);
        repeat (2) @(posedge clk);
        #1;
        check(rx_data, 8'hC3, "second_frame_rx_data");
        check(framing_err_latched, 1'b0, "no_false_framing_error_on_good_frames");

        rx = 1'b1;
        repeat (8) @(posedge clk);

        // framing error: stop bit driven low instead of high
        framing_err_latched = 1'b0;
        bad_frame_data = 8'h11;
        drive_bit(1'b0); // start
        for (i = 0; i < 8; i = i + 1)
            drive_bit(bad_frame_data[i]);
        drive_bit(1'b0); // bad stop bit
        repeat (2) @(posedge clk);
        #1;
        check(framing_err_latched, 1'b1, "framing_error_detected");
        check(rx_data, 8'h11, "framing_error_still_captures_data");

        rx = 1'b1;
        repeat (8) @(posedge clk);

        if (errors == 0)
            $display("UART_RX TB: PASS (%0d checks)", checks);
        else
            $display("UART_RX TB: FAIL (%0d/%0d checks failed)", errors, checks);

        $finish;
    end
endmodule
