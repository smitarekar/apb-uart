# apb-uart

An APB-slave UART peripheral in Verilog: baud generator, transmitter,
16x-oversampled receiver, and a memory-mapped register file.

**Status:** work in progress — see commit history for build-up order.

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
