`timescale 1ns / 1ps

// Full integration test: drives the APB slave interface with real
// setup/access-phase transfers and loops tx back into rx on the board
// (no external UART needed to verify the whole chip-to-chip path).
module tb_apb_uart;
    localparam ADDR_STATUS  = 4'h0;
    localparam ADDR_TXDATA  = 4'h4;
    localparam ADDR_RXDATA  = 4'h8;
    localparam ADDR_BAUDDIV = 4'hC;

    reg clk = 0;
    reg rst;
    reg         PSEL, PENABLE, PWRITE;
    reg  [3:0]  PADDR;
    reg  [31:0] PWDATA;
    wire [31:0] PRDATA;
    wire        PREADY;
    wire        serial_line;

    integer errors = 0;
    integer checks = 0;

    apb_uart_top dut (
        .clk(clk), .rst(rst),
        .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE),
        .PADDR(PADDR), .PWDATA(PWDATA), .PRDATA(PRDATA), .PREADY(PREADY),
        .tx(serial_line), .rx(serial_line) // loopback
    );

    always #5 clk = ~clk;

    task apb_write(input [3:0] addr, input [31:0] data);
        begin
            @(negedge clk);
            PSEL = 1; PENABLE = 0; PWRITE = 1; PADDR = addr; PWDATA = data;
            @(negedge clk);
            PENABLE = 1;
            @(posedge clk); // PREADY=1: transfer completes this edge
            @(negedge clk);
            PSEL = 0; PENABLE = 0; PWRITE = 0;
        end
    endtask

    task apb_read(input [3:0] addr, output [31:0] data);
        begin
            @(negedge clk);
            PSEL = 1; PENABLE = 0; PWRITE = 0; PADDR = addr;
            @(negedge clk);
            PENABLE = 1;
            @(posedge clk);
            data = PRDATA;
            @(negedge clk);
            PSEL = 0; PENABLE = 0;
        end
    endtask

    task check(input [31:0] actual, input [31:0] expected, input [127:0] name);
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("FAIL [%0s] got=%h expected=%h", name, actual, expected);
            end else begin
                $display("PASS [%0s] = %h", name, actual);
            end
        end
    endtask

    reg [31:0] rdata;

    initial begin
        rst = 1; PSEL = 0; PENABLE = 0; PWRITE = 0; PADDR = 0; PWDATA = 0;
        repeat (4) @(posedge clk);
        rst = 0;
        repeat (4) @(posedge clk);

        // fast divisor for simulation: 4 clk cycles per tick16
        apb_write(ADDR_BAUDDIV, 32'd4);
        apb_read(ADDR_BAUDDIV, rdata);
        check(rdata, 32'd4, "bauddiv_readback");

        // send one byte, then read it back through the loopback
        apb_write(ADDR_TXDATA, 32'h3C);

        // one frame = 10 bits * 16 ticks * div(4) clk cycles = 640 cycles; margin to 900
        repeat (900) @(posedge clk);

        apb_read(ADDR_STATUS, rdata);
        check(rdata[1], 1'b1, "status_rx_valid_after_frame");
        check(rdata[0], 1'b0, "status_tx_not_busy_after_frame");
        check(rdata[2], 1'b0, "status_no_framing_error");

        apb_read(ADDR_RXDATA, rdata);
        check(rdata[7:0], 8'h3C, "loopback_byte_matches");

        apb_read(ADDR_STATUS, rdata);
        check(rdata[1], 1'b0, "rx_valid_clears_after_read");

        // second byte, back-to-back, different value
        apb_write(ADDR_TXDATA, 32'hA7);
        repeat (900) @(posedge clk);
        apb_read(ADDR_RXDATA, rdata);
        check(rdata[7:0], 8'hA7, "second_loopback_byte_matches");

        if (errors == 0)
            $display("APB_UART TB: PASS (%0d checks)", checks);
        else
            $display("APB_UART TB: FAIL (%0d/%0d checks failed)", errors, checks);

        $finish;
    end
endmodule
