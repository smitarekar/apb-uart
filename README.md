# apb-uart

An APB-slave UART peripheral in Verilog — baud generator, transmitter,
a properly 16x-oversampled receiver (not just "sample on every tick"),
and a small memory-mapped register file sitting behind it.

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

[`docs/register_map.md`](docs/register_map.md) has the block diagram,
the register layout, and a couple of gotchas worth knowing about
before you use this thing from software.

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
docs/   register map + block diagram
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
