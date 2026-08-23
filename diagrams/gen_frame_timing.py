import sys
sys.path.insert(0, str(__import__("pathlib").Path(__file__).resolve().parent))
from svgdiagram import Diagram, FILL

d = Diagram(1720, 430, "apb-uart: one UART frame at 16x oversampling",
            "uart_rx.v -- start-bit glitch check at tick 7, every bit sampled at tick 15")

cells = ["START", "D0", "D1", "D2", "D3", "D4", "D5", "D6", "D7", "STOP"]
cell_w = 150
x0, y0, h = 60, 150, 90

for i, name in enumerate(cells):
    x = x0 + i * cell_w
    color = "purple" if name == "START" else ("green" if name == "STOP" else "blue")
    d.box(x, y0, cell_w, h, name, color, rounded=False, fontsize=12, bold=True)
    # 16 tick marks inside the cell
    for t in range(17):
        tx = x + t * (cell_w / 16)
        tall = t in (7, 15)
        d.parts.append(
            f'<line x1="{tx}" y1="{y0+h}" x2="{tx}" y2="{y0+h + (16 if tall else 8)}" '
            f'stroke="#999999" stroke-width="1"/>'
        )
    d.text(x + 2, y0 + h + 34, "0", fontsize=9, color="#999999")
    d.text(x + 7*(cell_w/16) - 4, y0 + h + 34, "7", fontsize=9, color="#999999")
    d.text(x + 15*(cell_w/16) - 6, y0 + h + 34, "15", fontsize=9, color="#999999")

    # sample marker at tick 15 for every cell (offset toward the bottom
    # of the cell so it never sits under the centered name label)
    sx = x + 15 * (cell_w / 16)
    d.parts.append(f'<circle cx="{sx}" cy="{y0 + h - 18}" r="4" fill="#d79b00"/>')

    if name == "START":
        gx = x + 7 * (cell_w / 16)
        d.parts.append(f'<circle cx="{gx}" cy="{y0 + h - 18}" r="4" fill="#b85450"/>')
        d.text(gx, y0 - 12, "glitch check", fontsize=10, color="#b85450", anchor="middle")

d.text(x0 + 3*cell_w + 15*(cell_w/16), y0 - 12, "sample (repeats every bit)", fontsize=10, color="#d79b00", anchor="middle")
d.text(x0, y0 - 40, "bit period (16 tick16 pulses)", fontsize=12, bold=True, color="#333333")

legend_y = d.legend([
    ("purple", "Start bit -- edge on rx triggers IDLE -> START"),
    ("blue", "8 data bits, LSB first, shifted in as {rx, shift_reg[7:1]}"),
    ("green", "Stop bit -- sampled low means framing_err"),
], 60, 300, row_h=18)

d.text(60, 300 + 3*18 + 20,
       "Red dot: START's glitch check at tick 7 -- if rx has already gone back high, it was noise, not a real start "
       "bit, and uart_rx returns to IDLE instead of decoding a phantom frame.", fontsize=11, color="#444444")
d.text(60, 300 + 3*18 + 42,
       "Orange dots: every bit (including START and STOP) is sampled at tick 15, the far side of the bit period "
       "from any edge -- the point least sensitive to clock drift between transmitter and receiver.",
       fontsize=11, color="#444444")

d.write("frame_timing.svg")
