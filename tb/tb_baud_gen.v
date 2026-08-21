`timescale 1ns / 1ps

module tb_baud_gen;
    reg clk = 0;
    reg rst;
    reg [15:0] div;
    wire tick16;

    integer errors = 0;
    integer checks = 0;
    integer i;
    integer tick_count;
    integer cycles_between_ticks;

    baud_gen dut (.clk(clk), .rst(rst), .div(div), .tick16(tick16));

    always #5 clk = ~clk;

    task check(input actual, input expected, input [127:0] name);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL [%0s] got=%b expected=%b", name, actual, expected);
            end
        end
    endtask

    initial begin
        rst = 1; div = 16'd8;
        repeat (2) @(posedge clk);
        rst = 0;

        // count clk cycles between the first two tick16 pulses; must equal div
        @(posedge clk);
        while (tick16 !== 1'b1) @(posedge clk);
        cycles_between_ticks = 0;
        @(posedge clk);
        while (tick16 !== 1'b1) begin
            cycles_between_ticks = cycles_between_ticks + 1;
            @(posedge clk);
        end
        cycles_between_ticks = cycles_between_ticks + 1; // count the tick edge itself
        checks = checks + 1;
        if (cycles_between_ticks != div) begin
            errors = errors + 1;
            $display("FAIL [tick_period] got=%0d expected=%0d", cycles_between_ticks, div);
        end

        // tick16 must be a single-cycle pulse, not held high
        @(posedge clk);
        #1 check(tick16, 1'b0, "tick_is_single_cycle");

        // over 5 periods, exactly 5 ticks should occur
        tick_count = 0;
        for (i = 0; i < 5 * div; i = i + 1) begin
            @(posedge clk);
            if (tick16 === 1'b1) tick_count = tick_count + 1;
        end
        checks = checks + 1;
        if (tick_count != 5) begin
            errors = errors + 1;
            $display("FAIL [tick_rate_over_window] got=%0d expected=5", tick_count);
        end

        if (errors == 0)
            $display("BAUD_GEN TB: PASS (%0d checks)", checks);
        else
            $display("BAUD_GEN TB: FAIL (%0d/%0d checks failed)", errors, checks);

        $finish;
    end
endmodule
