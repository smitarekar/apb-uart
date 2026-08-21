`timescale 1ns / 1ps

module tb_uart_tx;
    reg clk = 0;
    reg rst;
    reg tick16;
    reg tx_start;
    reg [7:0] tx_data;
    wire tx, tx_busy;

    integer errors = 0;
    integer checks = 0;
    integer i;

    uart_tx dut (
        .clk(clk), .rst(rst), .tick16(tick16),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx), .tx_busy(tx_busy)
    );

    always #5 clk = ~clk;

    // free-running tick16, one pulse every 4 clk cycles (fast sim; the
    // real ratio to baud is set by baud_gen, not by uart_tx itself)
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

    task check(input actual, input expected, input [127:0] name);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL [%0s] got=%b expected=%b", name, actual, expected);
            end
        end
    endtask

    // advance exactly one bit period (16 tick16 pulses) then sample tx
    task wait_one_bit;
        begin
            repeat (16) @(posedge tick16);
        end
    endtask

    reg [7:0] expected_bits; // LSB-first order, matches tx_data

    initial begin
        rst = 1; tx_start = 0; tx_data = 8'h00;
        repeat (4) @(posedge clk);
        rst = 0;

        // idle line must be high, not busy
        #1 check(tx, 1'b1, "idle_line_high");
        #0 check(tx_busy, 1'b0, "idle_not_busy");

        // send 0xA5 = 1010_0101
        tx_data = 8'hA5;
        expected_bits = 8'hA5;
        @(posedge clk);
        tx_start = 1;
        @(posedge clk);
        tx_start = 0;

        #1 check(tx_busy, 1'b1, "busy_during_tx");

        // start bit: must be low for the whole bit period
        wait_one_bit();
        #1 check(tx, 1'b0, "start_bit_low");

        // 8 data bits, LSB first
        for (i = 0; i < 8; i = i + 1) begin
            wait_one_bit();
            #1 check(tx, expected_bits[i], "data_bit");
        end

        // stop bit: must be high
        wait_one_bit();
        #1 check(tx, 1'b1, "stop_bit_high");

        // back to idle (allow one extra clk edge for the tick16->DUT
        // registered-signal latency to settle, same as between any two
        // bit checks above where the next wait_one_bit() absorbs it)
        @(posedge clk);
        #1 check(tx_busy, 1'b0, "busy_clears_after_stop");

        if (errors == 0)
            $display("UART_TX TB: PASS (%0d checks)", checks);
        else
            $display("UART_TX TB: FAIL (%0d/%0d checks failed)", errors, checks);

        $finish;
    end
endmodule
