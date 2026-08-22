# apb-uart

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![HDL: Verilog](https://img.shields.io/badge/HDL-Verilog-blue.svg)

An APB-slave UART peripheral in Verilog — baud generator, transmitter,
a properly 16x-oversampled receiver (not just "sample on every tick"),
and a small memory-mapped register file sitting behind it.

| | |
|---|---|
| Tests | 7/7 passing (`cd sim && make sim`) |
| Register file | 4 registers, word-addressed (`PADDR[3:2]`) |
| RX sampling | 16x oversampled, glitch-checked start-bit detection |
| Toolchain | Icarus Verilog |

## Contents

- [Register map](#register-map)
- [Why 16x oversampling and not just sampling on tick16 directly](#why-16x-oversampling-and-not-just-sampling-on-tick16-directly)
- [Layout](#layout)
- [Building it](#building-it)
- [License](#license)

```
$ cd sim && make sim
...
PASS [bauddiv_readback] = 00000004
PASS [alid_after_frame] = 00000001
PASS [busy_after_frame] = 00000000
PASS [no_framing_error] = 00000000
PASS [ack_byte_matches] = 0000003c
PASS [lears_after_read] = 00000000
PASS [ack_byte_matches] = 000000a7
APB_UART TB: PASS (7 checks)
```

## Register map

![apb-uart block diagram](docs/diagrams/block_diagram.svg)

Word-addressed — `PADDR[3:2]` picks the register, `PADDR[1:0]` is
ignored. Everything's 32 bits wide but most of that is unused, only
the bits listed below actually mean anything.

| Offset | Name    | Access | Bits    | Description |
|--------|---------|--------|---------|-------------|
| 0x0    | STATUS  | RO     | [0]     | `tx_busy` — 1 while a byte is being shifted out |
|        |         |        | [1]     | `rx_valid` — 1 when a received byte is sitting in RXDATA |
|        |         |        | [2]     | `framing_err` — set (sticky, alongside the byte in RXDATA) if the last frame's stop bit wasn't 1 |
| 0x4    | TXDATA  | WO     | [7:0]   | Write a byte here to send it. Check STATUS first — it's ignored while `tx_busy` is set. |
| 0x8    | RXDATA  | RO     | [7:0]   | Last received byte. Reading it clears `rx_valid`. |
| 0xC    | BAUDDIV | RW     | [15:0]  | `div = clk_freq / (baud_rate * 16)`. Resets to 1, so you need to set this before doing anything else. |

### How I'd actually use it from software

```
BAUDDIV = clk_freq / (baud_rate * 16)   // once, at init

// transmit
while (STATUS.tx_busy) ;
TXDATA = byte_to_send

// receive
if (STATUS.rx_valid) {
    byte = RXDATA           // also clears rx_valid
    if (STATUS.framing_err) { /* handle */ }
}
```

### Things to know before you use this

- Nothing stops you from writing TXDATA while `tx_busy` is set — it'll
  just corrupt whatever frame is currently going out. Same story with
  BAUDDIV: it feeds straight into `baud_gen`, so changing it mid-frame
  changes the bit timing mid-frame. Both are on the software side to
  get right; I found this out the hard way while writing the
  [verification environment](https://github.com/smitarekar/apb-uart-verification) —
  see that repo's README for the actual story.
- There's no interrupt line, it's purely polled. Wiring `irq = rx_valid`
  out would be the obvious next step if this needed to sit behind
  something less willing to busy-wait.

## Why 16x oversampling and not just sampling on tick16 directly

A receiver that just samples whenever the baud tick fires has no idea
where in the bit period it actually is relative to the transmitter —
if the two clocks are off by even a little, you drift into sampling
right at a bit edge instead of the middle of it. Real UART receivers
oversample (usually 16x) specifically so they can find the start-bit
edge, then sample every bit dead in the middle where it's furthest
from any transition. `uart_rx.v` does exactly that, including a
glitch check at the start-bit's midpoint before it commits to
decoding the rest of the frame. It's more logic than the naive
version, but it's also the part of this design I'd actually trust
against a real transmitter with a slightly different clock.

## Layout

```
rtl/    baud_gen, uart_tx, uart_rx, apb_uart_top (APB slave wrapper)
tb/     per-module testbenches + full loopback integration test
sim/    Makefile for Icarus Verilog
docs/   block diagram
```

## Building it

```
cd sim
make sim
```

`tb_apb_uart.v` loops `tx` straight back into `rx` in the testbench
itself, so the whole APB-write → serial-out → serial-in → APB-read
path gets exercised without needing a second physical UART.

## License

MIT — see [LICENSE](LICENSE).
