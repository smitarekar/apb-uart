import sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parent))
from svgdiagram import Diagram

d = Diagram(1560, 620, "apb-uart: block diagram",
            "APB register access on the left, serial bit I/O on the right")

apb = d.container(20, 90, 200, 420, "APB SLAVE INTERFACE")
d.text(40, 130, "PSEL", fontsize=12, color="#333")
d.text(40, 160, "PENABLE", fontsize=12, color="#333")
d.text(40, 190, "PWRITE", fontsize=12, color="#333")
d.text(40, 220, "PADDR[3:2]", fontsize=12, color="#333")
d.text(40, 250, "PWDATA[31:0]", fontsize=12, color="#333")
d.text(40, 460, "PRDATA[31:0]", fontsize=12, color="#333")

decode = d.box(260, 110, 220, 90, "apb_uart_top\naddress decode +\none-cycle tx_start pulse", "purple", fontsize=10)
regs = d.box(260, 230, 220, 240, "registers\nSTATUS (RO)\nTXDATA (WO)\nRXDATA (RO)\nBAUDDIV (RW)", "green", fontsize=11)

baud = d.box(560, 110, 190, 80, "baud_gen\ncnt == div-1 -> tick16", "blue", fontsize=10, bold=True)
tx = d.box(560, 260, 190, 90, "uart_tx\nstart / 8 data (lsb first) / stop\nadvances 1 bit / 16 ticks", "blue", fontsize=9, bold=True)
rx = d.box(560, 400, 190, 110, "uart_rx\nglitch-checked start detect,\nmid-bit sample, 8 data / stop", "blue", fontsize=9, bold=True)

tx_pin = d.box(860, 285, 110, 40, "tx pin", "white")
rx_pin = d.box(860, 435, 110, 40, "rx pin", "white")

e = d.edge
e([(220, 130), decode["w"]])
e([(220, 160), decode["w"]])
e([(220, 190), decode["w"]])
e([(220, 220), decode["w"]])
e([(220, 250), (240,250), (240, regs["c"][1]-10), regs["w"]], label="write path")
e([regs["e"], (500, regs["c"][1]-10), (500, 460), (220, 460)], label="read path (PRDATA mux)", color="#333")

e([regs["c"], baud["w"]], label="BAUDDIV.div", label_pos=0.3)
e([baud["s"], tx["n"]], label="tick16")
e([baud["s"], (655, 210), (790, 210), (790, 400), rx["n"]], label="tick16", label_pos=0.75)
e([decode["e"], (500,150), (500,300), tx["w"]], label="tx_start / TXDATA", label_pos=0.85)
e([tx["e"], tx_pin["w"]], label="tx")
e([rx_pin["w"], rx["e"]], label="rx", color="#333")

legend_y = d.legend([
    ("purple", "APB decode / control"),
    ("green", "Memory-mapped registers"),
    ("blue", "Serial datapath -- baud generator, TX, RX"),
    ("white", "Physical pins"),
], 20, 545, row_h=18)

d.write("block_diagram.svg")
