# apb-uart

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![HDL: Verilog](https://img.shields.io/badge/HDL-Verilog-blue.svg)

An APB-slave UART peripheral written in Verilog ("slave" meaning the
side that responds to bus commands, as opposed to a "master," like a
CPU, that issues them). In plain terms: this is a small digital
circuit design that lets a chip send and receive bytes over a plain
two-wire serial connection (the same basic idea as an old RS-232
serial port), controlled through ARM's APB (Advanced Peripheral Bus) —
a standard way for one part of a chip to read and write another
part's registers. Verilog is a hardware description language (HDL):
code that describes a circuit's structure, not a program that runs on
a CPU. If any of that is new territory, the collapsible section right
below spells out every term before it gets used.

This design includes a baud generator (sets how fast bits go out, in
bits per second), a transmitter, a properly 16x-oversampled receiver
(samples each incoming bit several times to find its true center,
rather than trusting a single sample — full explanation further down),
and a small set of memory-mapped registers (named storage locations
software can read and write, listed below) tying it all together.

<details>
<summary>For readers new to this</summary>

- **HDL (Hardware Description Language) / Verilog** — code that
  describes a digital circuit's structure and behavior, not a program
  that runs on a processor. Verilog gets compiled ("synthesized") into
  an actual arrangement of logic gates, either on a real chip or an
  FPGA (a chip that can be reconfigured to be any circuit). This
  repo's Verilog never "executes" top to bottom the way Python or C
  does — it describes hardware that then runs continuously, all at
  once, every clock cycle.
- **RTL (Register-Transfer Level)** — the specific style of hardware
  description used here: a circuit described as data moving between
  registers (small pieces of memory that each hold one value) on every
  clock cycle, plus the logic that computes each register's next
  value. The `rtl/` folder holds this repo's actual circuit
  description.
- **Testbench / simulation** — before any of this touches real
  hardware, a *testbench* (`tb/`) is itself more Verilog code that
  generates test inputs, feeds them to the circuit description, and
  checks the outputs — running entirely in software, on an ordinary
  computer, through a *simulator* (this repo uses Icarus Verilog,
  linked in [References](#references)). "Passing a test" here means
  the simulated circuit produced the expected output, not that a chip
  was built.
- **UART (Universal Asynchronous Receiver/Transmitter)** — a way for
  two devices to send bytes to each other over a plain wire, one bit
  at a time, with no shared clock signal between them (that's the
  "asynchronous" part — both sides just agree on a speed ahead of
  time). It's the same basic idea behind old RS-232 serial ports, and
  it still shows up everywhere for talking to sensors, GPS modules,
  debug consoles, and similar. Each byte goes out as a "frame": a
  start bit (announces "a byte is coming"), 8 data bits, then a stop
  bit (announces "that's the whole byte").
- **APB (Advanced Peripheral Bus)** — one of ARM's standard on-chip
  bus protocols, used here as the interface between "whatever else is
  on the chip" (typically a CPU) and this UART. It defines a small
  fixed set of wires for address, data, and handshaking, so any
  APB-compliant block can talk to any other one without custom glue
  logic in between.
- **Register** — a small named storage location a chip exposes so
  software can read or write it: the same idea as a variable, but
  implemented in hardware and reached at a specific address. This
  repo's register map (below) lists exactly which addresses do what.
- **Baud rate** — how fast bits go out on the wire, in bits per
  second. Both sides of a UART connection have to agree on this number
  ahead of time, since there's no shared clock to synchronize on.

</details>

| | |
|---|---|
| Tests | 7/7 passing (`cd sim && make sim`) |
| Register file | 4 registers, word-addressed (`PADDR[3:2]`) |
| RX sampling | 16x oversampled, glitch-checked start-bit detection |
| Toolchain | Icarus Verilog |

## Contents

- [Architecture](#architecture)
- [Register map](#register-map)
- [Why 16x oversampling and not just sampling on tick16 directly](#why-16x-oversampling-and-not-just-sampling-on-tick16-directly)
- [Layout](#layout)
- [Building it](#building-it)
- [References](#references)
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

## Architecture

The big picture first, no signal names — what goes in, what this
design does with it, what comes out:

![The big picture: what apb-uart does](docs/diagrams/concept.svg)

Software on one side talks in whole bytes, through the registers
described above. This design's job is turning that into individual
bits sent one at a time over a wire to whatever's on the other end,
and turning incoming bits back into bytes on the way in.

The detailed view below shows exactly how, block by block: the APB bus
signals on the left (the actual wires the protocol defines — `PSEL`,
`PENABLE`, `PWRITE` for handshaking, `PADDR`/`PWDATA`/`PRDATA` for the
address and data being transferred), `apb_uart_top` decoding those
into register reads/writes, one shared `baud_gen` driving both
directions' timing, and the receive/transmit paths on the right.

![apb-uart block diagram](docs/diagrams/block_diagram.svg)

## Register map

Word-addressed — `PADDR[3:2]` picks the register, `PADDR[1:0]` is
ignored. (`[3:2]` is bit-range notation: bits 3 down to 2 of the
signal — used throughout this document the same way.) Everything's 32
bits wide but most of that is unused, only the bits listed below
actually mean anything. `RO`/`WO`/`RW` mean read-only, write-only, and
read-write.

| Offset | Name    | Access | Bits    | Description |
|--------|---------|--------|---------|-------------|
| 0x0    | STATUS  | RO     | [0]     | `tx_busy` — 1 while a byte is being shifted out |
|        |         |        | [1]     | `rx_valid` — 1 when a received byte is sitting in RXDATA |
|        |         |        | [2]     | `framing_err` — set if the last frame's stop bit wasn't 1, and "sticky": it stays set (alongside the byte in RXDATA) until software reads it, rather than clearing itself |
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
- There's no interrupt line (a way for hardware to signal the CPU
  without being polled), it's purely polled — software has to keep
  checking STATUS itself. Wiring `irq = rx_valid` out would be the
  obvious next step if this needed to sit behind something less
  willing to busy-wait.

## Why 16x oversampling and not just sampling on tick16 directly

A receiver that just samples whenever the baud tick fires has no idea
where in the bit period (the time one bit occupies on the wire) it
actually is relative to the transmitter — if the two clocks are off by
even a little, you drift into sampling right at a bit edge instead of
the middle of it. Real UART receivers oversample (usually 16x, meaning
16 samples per bit period instead of 1) specifically so they can find
the start-bit edge, then sample every bit dead in the middle where
it's furthest from any transition. `uart_rx.v` does exactly that,
including a glitch check at the start-bit's midpoint before it commits
to decoding the rest of the frame. It's more logic than the naive
version, but it's also the part of this design I'd actually trust
against a real transmitter with a slightly different clock.

## Layout

```
rtl/    baud_gen, uart_tx, uart_rx, apb_uart_top (APB slave wrapper)
tb/     per-module testbenches + full loopback integration test
sim/    Makefile for Icarus Verilog
docs/   architecture diagrams
```

## Building it

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/), a
free, open-source Verilog simulator.

```
cd sim
make sim
```

`tb_apb_uart.v` loops `tx` straight back into `rx` in the testbench
itself (a "loopback" test), so the whole APB-write → serial-out →
serial-in → APB-read path gets exercised without needing a second
physical UART.

## References

Every link below was checked at the time this was written.

- [AMBA APB Protocol Specification](https://developer.arm.com/documentation/ihi0024/latest/) —
  ARM's official specification for the bus protocol this design
  implements as a slave device.
- [IEEE 1364-2005: IEEE Standard for Verilog Hardware Description Language](https://standards.ieee.org/ieee/1364/3641/) —
  the language standard `rtl/`'s Verilog is written against.
- [Icarus Verilog](https://steveicarus.github.io/iverilog/) — the
  open-source simulator used to build and run every test in this
  repo.

## License

MIT — see [LICENSE](LICENSE).
