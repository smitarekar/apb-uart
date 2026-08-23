![apb-uart](diagrams/banner.svg)

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![HDL: Verilog](https://img.shields.io/badge/HDL-Verilog-blue.svg)
![Bus: APB3](https://img.shields.io/badge/bus-APB3-6f42c1.svg)
![Sim: Icarus](https://img.shields.io/badge/sim-Icarus%2013.0-555.svg)

# apb-uart

An APB-slave UART peripheral in Verilog: a baud generator, a transmitter, a
16x-oversampled receiver, and a small memory-mapped register file tying them
together, so a CPU on an APB bus can send and receive serial bytes by reading and
writing four registers.

This is the first of three repos telling one story. The verification environment
lives in
[apb-uart-verification](https://github.com/smitarekar/apb-uart-verification) and
the physical design lives in
[uart-asic-flow](https://github.com/smitarekar/uart-asic-flow).

## At a glance

| | |
|---|---|
| Tests | 4/4 testbenches passing, 29 checks total |
| Methodology | directed, self-checking Verilog testbenches |
| Checking | expected values inside each testbench; loopback for integration |
| Coverage | none collected; no assertions, no covergroups |
| Register file | 4 registers, word-addressed on `PADDR[3:2]` |
| RX sampling | 16x oversampled, glitch-checked start-bit detection |
| Wait states | zero; `PREADY` tied high |
| Toolchain | Icarus Verilog 13.0 |

```
$ make -C sim sim
cd .. && iverilog -o sim/tb_baud_gen.vvp rtl/baud_gen.v tb/tb_baud_gen.v && vvp sim/tb_baud_gen.vvp
BAUD_GEN TB: PASS (3 checks)
tb/tb_baud_gen.v:71: $finish called at 595000 (1ps)
cd .. && iverilog -o sim/tb_uart_tx.vvp rtl/uart_tx.v tb/tb_uart_tx.v && vvp sim/tb_uart_tx.vvp
UART_TX TB: PASS (14 checks)
tb/tb_uart_tx.v:102: $finish called at 6446000 (1ps)
cd .. && iverilog -o sim/tb_uart_rx.vvp rtl/uart_rx.v tb/tb_uart_rx.v && vvp sim/tb_uart_rx.vvp
UART_RX TB: PASS (5 checks)
tb/tb_uart_rx.v:120: $finish called at 19495000 (1ps)
cd .. && iverilog -o sim/apb_uart.vvp rtl/baud_gen.v rtl/uart_tx.v rtl/uart_rx.v rtl/apb_uart_top.v tb/tb_apb_uart.v
cd .. && vvp sim/apb_uart.vvp
PASS [bauddiv_readback] = 00000004
PASS [status_rx_valid_after_frame] = 00000001
PASS [status_tx_not_busy_after_frame] = 00000000
PASS [status_no_framing_error] = 00000000
PASS [loopback_byte_matches] = 0000003c
PASS [rx_valid_clears_after_read] = 00000000
PASS [second_loopback_byte_matches] = 000000a7
APB_UART TB: PASS (7 checks)
tb/tb_apb_uart.v:111: $finish called at 18290000 (1ps)
```

## Why this is hard

A UART receiver never sees the transmitter's clock. Only one wire connects them,
and it carries data, not timing. The receiver has to work out where each bit begins
and ends from the shape of the signal alone.

Both ends agree in advance on a bit rate, but agreeing on a number is not the same
as agreeing on a clock. Two crystals nominally at the same frequency drift apart by
tens or hundreds of parts per million. Over a ten-bit frame that error accumulates,
and a receiver that samples on a fixed schedule walks steadily toward the edge of
each bit -- the moment the wire is least settled and most likely to be read wrong.

So the receiver has to do two things a transmitter never does. Find the exact
moment a frame starts, from a falling edge that might equally well be noise. And
then keep sampling near the middle of each bit despite a clock that is quietly
wrong.

## How it works

```mermaid
flowchart LR
  apb["APB3 slave<br/>PSEL, PENABLE, PWRITE"] --> dec["apb_uart_top<br/>address decode"]
  dec --> regs["registers<br/>STATUS TXDATA RXDATA BAUDDIV"]
  regs --> bg["baud_gen<br/>div counter"]
  bg -->|"tick16"| tx["uart_tx<br/>serializer"]
  bg -->|"tick16"| rx["uart_rx<br/>sampler"]
  tx --> txp["tx pin"]
  rxp["rx pin"] --> rx
  rx --> regs

  classDef input fill:#bfdbfe,stroke:#64748b,stroke-width:1px,color:#1a1a1a
  classDef process fill:#c7d2fe,stroke:#64748b,stroke-width:1px,color:#1a1a1a
  classDef storage fill:#99f6e4,stroke:#64748b,stroke-width:1px,color:#1a1a1a
  classDef external fill:#fde68a,stroke:#64748b,stroke-width:1px,color:#1a1a1a

  class apb,dec input
  class bg,tx,rx process
  class regs storage
  class txp,rxp external
```

Blue is control and decode, indigo is the timing and datapath logic, green is
state, yellow is the boundary of the chip. One shared `baud_gen.v` drives both
directions, so transmit and receive always agree on bit rate even though they run
independently. `apb_uart_top.v` ties `PREADY` high, so every register access
completes inside the APB access phase with no wait states.

### The frame

```text
       one bit time = 16 ticks of tick16

 idle        start   d0    d1    d2    d3    d4    d5    d6    d7  stop
 ___________       _____ _____ _____ _____ _____ _____ _____ _____ ____
            \_____X_____X_____X_____X_____X_____X_____X_____X_____/
               ^     ^     ^     ^     ^     ^     ^     ^     ^
            tick 7, then one sample every 16 ticks from there
```

The line idles high. A falling edge is a candidate start bit. Data goes out least
significant bit first, and the stop bit returns the line high, which is what makes
the next falling edge unambiguous.

### The receiver, as a state machine

```mermaid
stateDiagram-v2
  [*] --> IDLE
  IDLE --> START: "rx falls"
  START --> IDLE: "tick 7 and rx high<br/>glitch, not a start bit"
  START --> DATA: "tick 7 and rx still low"
  DATA --> DATA: "tick 15, shift in bit,<br/>bit_idx < 7"
  DATA --> STOP: "tick 15 and bit_idx == 7"
  STOP --> IDLE: "tick 15, latch byte,<br/>framing_err = not rx"
```

This is where the oversampling earns its cost. On a falling edge `uart_rx.v` enters
`START` and counts seven ticks, which lands in the middle of the supposed start
bit. If the line has gone back high by then it was noise, and the receiver returns
to `IDLE` having lost nothing. If it is still low, the counter resets and every
subsequent bit is sampled fifteen ticks later.

That reset is the whole trick. By re-zeroing the counter at the middle of the start
bit, every later sample lands near the middle of its bit rather than near an edge,
which is the point furthest from any transition and therefore the least sensitive
to the two clocks disagreeing.

## Verification

Four self-checking directed testbenches, 29 checks between them, run by
`make -C sim sim`.

```mermaid
flowchart LR
  bg["tb_baud_gen<br/>3 checks"] --> dut1["baud_gen"]
  tx["tb_uart_tx<br/>14 checks"] --> dut2["uart_tx"]
  rx["tb_uart_rx<br/>5 checks"] --> dut3["uart_rx"]
  top["tb_apb_uart<br/>7 checks"] --> dut4["apb_uart_top<br/>tx looped back to rx"]

  classDef input fill:#bfdbfe,stroke:#64748b,stroke-width:1px,color:#1a1a1a
  classDef storage fill:#99f6e4,stroke:#64748b,stroke-width:1px,color:#1a1a1a

  class bg,tx,rx,top input
  class dut1,dut2,dut3,dut4 storage
```

**Stimulus** is directed, not randomized. Each testbench drives a hand-written
sequence chosen to hit the behaviour that module is responsible for.

**Checking** is expected values written into the testbench beside the stimulus that
produced them. `tb_apb_uart.v` is the integration test: it wires `tx` straight back
into `rx` inside the testbench, so a byte written over APB travels out as a serial
frame, comes back in, and is read out over APB again. That closes the whole path
without a second physical UART, and it is what the `loopback_byte_matches` check
proves.

**No coverage is collected here**, and there are no SystemVerilog assertions and no
covergroups. That is deliberate rather than accidental: the constrained-random
stimulus, functional coverage model and scoreboard live in
[apb-uart-verification](https://github.com/smitarekar/apb-uart-verification), which
treats this repo's RTL as a pinned submodule. These four testbenches are the
directed, RTL-adjacent layer underneath that, and the two are meant to be read
together.

**What is not verified here.** No baud-drift testing, so the oversampling argument
above is reasoned rather than measured against a deliberately skewed transmitter.
No back-to-back frame stress. No randomized byte patterns; the loopback uses two
fixed values, `0x3c` and `0xa7`.

## Design decisions

**16x oversampling rather than sampling once per bit.** Sampling once per bit
requires the receiver's clock to already be in phase with the transmitter's, which
it never is. Oversampling buys phase information: it costs a 4-bit counter and a
small FSM, and in exchange the receiver can locate the start edge, reject noise on
it, and re-centre itself once per frame. Rejected alternative: a fixed sampling
schedule, which is smaller and fails against any real transmitter.

**A glitch check at the start-bit midpoint, not on the edge itself.** Checking the
line again seven ticks after the falling edge costs one extra state and rejects any
disturbance shorter than half a bit. Rejected alternative: trusting the edge, which
turns a noise spike into a spurious byte and, worse, into a framing error the
software has to reason about.

**Zero wait states.** `PREADY` is tied high. Every register is a flop or a mux
away, so there is nothing to wait for, and returning a wait state would be
ceremony. This does mean the peripheral cannot ever stall the bus, which is a
property worth knowing rather than a limitation.

**Word-addressed registers on `PADDR[3:2]`.** Four registers, byte lanes ignored.
Rejected alternative: byte-addressable registers with strobes, which for four
32-bit-aligned registers adds decode logic to support accesses nobody makes.

**No FIFO.** One byte of buffering in each direction. Rejected alternative: even a
shallow FIFO, which would remove the software timing constraint but roughly double
the register file and add depth and threshold state. For a peripheral this is a
real tradeoff rather than an oversight, and the consequence is stated plainly in
[Limitations](#limitations-and-next-steps).

## Interface reference

Word-addressed: `PADDR[3:2]` picks the register, `PADDR[1:0]` is ignored. Bits
`[31:16]` are reserved on every register.

```text
STATUS [15:0]
 15                             3      2         1        0
+--------------------------------+-----------+--------+--------+
|              RSVD              |FRAMING_ERR|RX_VALID|TX_BUSY |
|              RSVD              |    RO     |   RO   |   RO   |
+--------------------------------+-----------+--------+--------+
```

| Offset | Name | Access | Bits | Description |
|---|---|---|---|---|
| `0x0` | `STATUS` | RO | `[0]` | `tx_busy`, 1 while a byte is being shifted out |
| | | | `[1]` | `rx_valid`, 1 when a received byte is sitting in `RXDATA` |
| | | | `[2]` | `framing_err`, set if the last frame's stop bit was not 1. Sticky: stays set alongside the byte in `RXDATA` until software reads it |
| `0x4` | `TXDATA` | WO | `[7:0]` | Write a byte to send it. Ignored while `tx_busy` is set |
| `0x8` | `RXDATA` | RO | `[7:0]` | Last received byte. Reading it clears `rx_valid` |
| `0xC` | `BAUDDIV` | RW | `[15:0]` | `div = clk_freq / (baud_rate * 16)`. Resets to 1, so set it before anything else |

| Module | Interface | What it does |
|---|---|---|
| `baud_gen.v` | `div -> tick16` | One-cycle pulse every `div` clock cycles |
| `uart_tx.v` | `tick16, tx_start, tx_data -> tx, tx_busy` | 1 start, 8 data LSB first, 1 stop, one bit per 16 ticks |
| `uart_rx.v` | `tick16, rx -> rx_data, rx_valid, framing_err` | Glitch-checked start detect, mid-bit sampling, framing check |
| `apb_uart_top.v` | APB3 slave plus `tx` and `rx` pins | Register decode, one-cycle `tx_start` pulse, RX latch |

### Using it

```c
BAUDDIV = clk_freq / (baud_rate * 16);   // once, at init

// transmit
while (STATUS & TX_BUSY) ;
TXDATA = byte_to_send;

// receive
if (STATUS & RX_VALID) {
    byte = RXDATA;                       // also clears rx_valid
    if (STATUS & FRAMING_ERR) { /* handle */ }
}
```

Two things software has to get right, because the hardware does not stop either.
Writing `TXDATA` while `tx_busy` is set corrupts the frame currently going out.
Changing `BAUDDIV` feeds `baud_gen.v` immediately, so doing it mid-frame changes
bit timing mid-frame. Both showed up while building the verification environment
next door.

## Build and run

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/) 13.0 and GNU Make.

```sh
make -C sim sim
```

That builds and runs all four testbenches in sequence.

## Repository layout

```text
.
|-- rtl/          baud_gen, uart_tx, uart_rx, apb_uart_top
|-- tb/           per-module testbenches plus the loopback integration test
|-- sim/          Makefile for Icarus Verilog
|-- diagrams/     banner, block diagram, frame timing, and their generators
|-- LICENSE
'-- README.md
```

## Limitations and next steps

- Polled only, no interrupt line. `STATUS` has to be read to learn anything.
  Wiring `irq = rx_valid` out would be the obvious next step behind anything
  unwilling to busy-wait.
- No FIFO, so a back-to-back byte stream needs software fast enough to service
  `rx_valid` and `tx_busy` every frame.
- No parity, no configurable data or stop-bit widths. Fixed at 8N1.
- No assertions and no functional coverage in this repo. Both belong here
  eventually, independent of what
  [apb-uart-verification](https://github.com/smitarekar/apb-uart-verification)
  collects.
- The oversampling argument is untested against real clock drift. A testbench that
  drives `rx` from a deliberately skewed baud source would turn the reasoning in
  [How it works](#how-it-works) into a measurement.

## References

- [AMBA APB Protocol Specification](https://developer.arm.com/documentation/ihi0024/latest/)
- [IEEE 1364-2005, Verilog Hardware Description Language](https://standards.ieee.org/ieee/1364/3641/)
- [Icarus Verilog](https://steveicarus.github.io/iverilog/)
- [apb-uart-verification](https://github.com/smitarekar/apb-uart-verification) -- the cocotb and pyuvm environment for this design
- [uart-asic-flow](https://github.com/smitarekar/uart-asic-flow) -- this design taken through OpenLane to GDSII

## License

MIT -- see [LICENSE](LICENSE).
