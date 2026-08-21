# Register Map

![apb-uart block diagram](diagrams/block_diagram.png)

(source: [`diagrams/block_diagram.drawio`](diagrams/block_diagram.drawio))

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

## How I'd actually use it from software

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

## Things to know before you use this

- Nothing stops you from writing TXDATA while `tx_busy` is set — it'll
  just corrupt whatever frame is currently going out. Same story with
  BAUDDIV: it feeds straight into `baud_gen`, so changing it mid-frame
  changes the bit timing mid-frame. Both are on the software side to
  get right; I found this out the hard way while writing the
  [verification environment](https://github.com/smitarekar/apb-uart-verification) —
  see that repo's `docs/verification_plan.md` for the actual story.
- There's no interrupt line, it's purely polled. Wiring `irq = rx_valid`
  out would be the obvious next step if this needed to sit behind
  something less willing to busy-wait.
