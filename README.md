# apb-uart

An APB-slave UART peripheral in Verilog: baud generator, transmitter,
16x-oversampled receiver, and a memory-mapped register file.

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

See [`docs/register_map.md`](docs/register_map.md) for the register
layout and a typical software sequence.

## Design notes

- RX uses genuine 16x oversampling: it locates the start-bit edge, waits
  8 ticks to reach the bit's midpoint and re-checks the line (rejects a
  glitch that looked like a start bit), then samples every subsequent
  bit — including the stop bit — at its midpoint. This is the standard
  approach and tolerates modest clock/baud mismatch between transmitter
  and receiver, unlike sampling on every tick.
- The integration test loops `tx` directly into `rx` on the same chip
  (`tb_apb_uart.v`) — no external UART needed to verify the whole
  APB-to-serial-and-back path in simulation.

## Layout

```
rtl/    baud_gen, uart_tx, uart_rx, apb_uart_top (APB slave wrapper)
tb/     per-module testbenches + full loopback integration test
sim/    Makefile for Icarus Verilog simulation
docs/   register map
```

## Build & simulate

```
cd sim
make sim
```

## License

MIT — see [LICENSE](LICENSE).
