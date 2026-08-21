`timescale 1ns / 1ps

// APB slave wrapper around baud_gen/uart_tx/uart_rx. Zero-wait-state
// (PREADY tied high). See docs/register_map.md for the register layout.
module apb_uart_top (
    input         clk,
    input         rst,

    // APB slave interface
    input         PSEL,
    input         PENABLE,
    input         PWRITE,
    input  [3:0]  PADDR,
    input  [31:0] PWDATA,
    output [31:0] PRDATA,
    output        PREADY,

    // serial pins
    output        tx,
    input         rx
);
    localparam ADDR_STATUS  = 2'b00;
    localparam ADDR_TXDATA  = 2'b01;
    localparam ADDR_RXDATA  = 2'b10;
    localparam ADDR_BAUDDIV = 2'b11;

    wire apb_write = PSEL && PENABLE && PWRITE;
    wire apb_read  = PSEL && PENABLE && !PWRITE;
    wire [1:0] reg_sel = PADDR[3:2];

    assign PREADY = 1'b1;

    reg  [15:0] baud_div;
    reg         tx_start;
    wire        tx_busy;
    wire [7:0]  rx_data_w;
    wire        rx_valid_w;
    wire        framing_err_w;
    reg         rx_valid_latched;
    reg         framing_err_latched;
    reg  [7:0]  rx_data_reg;
    wire        tick16;

    baud_gen u_baud (.clk(clk), .rst(rst), .div(baud_div), .tick16(tick16));

    uart_tx u_tx (
        .clk(clk), .rst(rst), .tick16(tick16),
        .tx_start(tx_start), .tx_data(PWDATA[7:0]),
        .tx(tx), .tx_busy(tx_busy)
    );

    uart_rx u_rx (
        .clk(clk), .rst(rst), .tick16(tick16), .rx(rx),
        .rx_data(rx_data_w), .rx_valid(rx_valid_w), .framing_err(framing_err_w)
    );

    // one-cycle tx_start pulse on an APB write to TXDATA
    always @(posedge clk) begin
        if (rst)
            tx_start <= 1'b0;
        else
            tx_start <= (apb_write && reg_sel == ADDR_TXDATA);
    end

    always @(posedge clk) begin
        if (rst)
            baud_div <= 16'd1; // avoid div-by-zero before software configures it
        else if (apb_write && reg_sel == ADDR_BAUDDIV)
            baud_div <= PWDATA[15:0];
    end

    // RX byte/valid/framing-error latch; clears rx_valid on an RXDATA read
    always @(posedge clk) begin
        if (rst) begin
            rx_valid_latched    <= 1'b0;
            framing_err_latched <= 1'b0;
            rx_data_reg         <= 8'd0;
        end else if (rx_valid_w) begin
            rx_data_reg         <= rx_data_w;
            rx_valid_latched    <= 1'b1;
            framing_err_latched <= framing_err_w;
        end else if (apb_read && reg_sel == ADDR_RXDATA) begin
            rx_valid_latched <= 1'b0;
        end
    end

    reg [31:0] prdata_r;
    always @(*) begin
        case (reg_sel)
            ADDR_STATUS:  prdata_r = {29'd0, framing_err_latched, rx_valid_latched, tx_busy};
            ADDR_RXDATA:  prdata_r = {24'd0, rx_data_reg};
            ADDR_BAUDDIV: prdata_r = {16'd0, baud_div};
            default:      prdata_r = 32'd0;
        endcase
    end
    assign PRDATA = prdata_r;
endmodule
