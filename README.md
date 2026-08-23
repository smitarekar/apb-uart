# apb-uart

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![HDL: Verilog](https://img.shields.io/badge/HDL-Verilog-blue.svg)

An APB-slave UART peripheral in Verilog: a baud generator, a
transmitter, a 16x-oversampled receiver, and a small memory-mapped
register file tying them together, so a CPU on an APB bus can send and
receive serial bytes by reading and writing four registers.

| | |
|---|---|
| Tests | 7/7 passing (`cd sim && make sim`) |
| Register file | 4 registers, word-addressed (`PADDR[3:2]`) |
| RX sampling | 16x oversampled, glitch-checked start-bit detection |
| Toolchain | Icarus Verilog |

```
$ cd sim && make sim
...
PASS [bauddiv_readback] = 00000004
PASS [status_rx_valid_after_frame] = 00000001
PASS [status_tx_not_busy_after_frame] = 00000000
PASS [status_no_framing_error] = 00000000
PASS [loopback_byte_matches] = 0000003c
PASS [rx_valid_clears_after_read] = 00000000
PASS [second_loopback_byte_matches] = 000000a7
APB_UART TB: PASS (7 checks)
```

## Architecture

![apb-uart block diagram](diagrams/block_diagram.svg)

APB bus signals decode into register reads/writes on the left. One
shared `baud_gen` drives the timing (`tick16`) for both the transmit
and receive paths, so TX and RX always agree on bit rate even though
they run independently. `apb_uart_top` is zero-wait-state (`PREADY`
tied high) -- every register access completes in the APB access phase
with no extra wait states.

## Register map

Word-addressed -- `PADDR[3:2]` picks the register, `PADDR[1:0]` is
ignored. `RO`/`WO`/`RW` mean read-only, write-only, read-write.

| Offset | Name    | Access | Bits    | Description |
|--------|---------|--------|---------|-------------|
| 0x0    | STATUS  | RO     | [0]     | `tx_busy` -- 1 while a byte is being shifted out |
|        |         |        | [1]     | `rx_valid` -- 1 when a received byte is sitting in RXDATA |
|        |         |        | [2]     | `framing_err` -- set if the last frame's stop bit wasn't 1; sticky, stays set alongside the byte in RXDATA until software reads it |
| 0x4    | TXDATA  | WO     | [7:0]   | Write a byte here to send it. Ignored while `tx_busy` is set. |
| 0x8    | RXDATA  | RO     | [7:0]   | Last received byte. Reading it clears `rx_valid`. |
| 0xC    | BAUDDIV | RW     | [15:0]  | `div = clk_freq / (baud_rate * 16)`. Resets to 1 -- set this before doing anything else. |

Typical usage:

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

Two things software has to get right, since the hardware doesn't stop
either: writing TXDATA while `tx_busy` is set corrupts the frame
currently going out, and changing BAUDDIV feeds `baud_gen` immediately
-- mid-frame, it changes bit timing mid-frame. See
[apb-uart-verification](https://github.com/smitarekar/apb-uart-verification)
for how this showed up while building the verification environment.
There's also no interrupt line; STATUS is purely polled. Wiring
`irq = rx_valid` out would be the obvious next step if this needed to
sit behind something less willing to busy-wait.

## Why 16x oversampling

![UART frame at 16x oversampling](diagrams/frame_timing.svg)

A receiver that samples on every baud tick has no idea where in the
bit period it actually is relative to the transmitter -- if the two
clocks are off by even a little, sampling drifts toward a bit edge
instead of the middle, where a signal is least stable. Oversampling at
16x lets `uart_rx.v` locate the start-bit edge, confirm it isn't noise
with a glitch check at the start bit's midpoint (tick 7), and then
sample every subsequent bit dead center (tick 15) -- the point
furthest from any transition, and therefore least sensitive to clock
drift between the two sides. It's more logic than sampling on every
tick directly, but it's the part of this design that actually holds up
against a real transmitter running off a slightly different clock.

## Module interface

| Module | Interface | What it does |
|---|---|---|
| `baud_gen.v` | `div -> tick16`, sync | Single-cycle pulse every `div` clock cycles |
| `uart_tx.v` | `tick16, tx_start, tx_data -> tx, tx_busy`, sync FSM | 1 start + 8 data (LSB first) + 1 stop bit, one bit per 16 ticks |
| `uart_rx.v` | `tick16, rx -> rx_data, rx_valid, framing_err`, sync FSM | Glitch-checked start detect, mid-bit sampling, framing check |
| `apb_uart_top.v` | APB slave (`PSEL/PENABLE/PWRITE/PADDR/PWDATA/PRDATA/PREADY`) + `tx`/`rx` pins | Register decode, one-cycle `tx_start` pulse generation, RX byte/valid/error latch |

## Layout

```
rtl/        baud_gen, uart_tx, uart_rx, apb_uart_top (APB slave wrapper)
tb/         per-module testbenches + full loopback integration test
sim/        Makefile for Icarus Verilog
diagrams/   block diagram + frame-timing diagram (SVG + generators)
```

## Building and simulating

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/).

```
cd sim
make sim
```

`tb_apb_uart.v` loops `tx` straight back into `rx` inside the
testbench, so the whole APB-write -> serial-out -> serial-in ->
APB-read path gets exercised without a second physical UART.

## Verification approach

Each of `baud_gen`, `uart_tx`, and `uart_rx` has its own self-checking
testbench before `tb_apb_uart.v` drives the whole thing through real
APB setup/access-phase transfers and a loopback. Deeper, class-based
UVM verification (constrained-random stimulus, functional coverage,
scoreboards) lives in the separate
[apb-uart-verification](https://github.com/smitarekar/apb-uart-verification)
repo -- this repo's own testbenches are the directed, RTL-adjacent
layer underneath that.

## Limitations / next steps

- Polled only, no interrupt line -- see [Register map](#register-map).
- No FIFO -- one byte of buffering in each direction (`TXDATA`,
  `RXDATA`). A back-to-back byte stream needs software fast enough to
  service `rx_valid`/`tx_busy` every frame.
- No parity bit, no configurable data/stop-bit widths -- fixed at
  8 data bits, no parity, 1 stop bit.

## References

- [AMBA APB Protocol Specification](https://developer.arm.com/documentation/ihi0024/latest/)
- [IEEE 1364-2005: IEEE Standard for Verilog Hardware Description Language](https://standards.ieee.org/ieee/1364/3641/)
- [Icarus Verilog](https://steveicarus.github.io/iverilog/)

## License

MIT -- see [LICENSE](LICENSE).
