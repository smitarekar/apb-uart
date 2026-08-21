# Register Map

Word-addressed (`PADDR[3:2]` selects the register; `PADDR[1:0]` ignored).
All registers are 32 bits; only the low bits listed are meaningful.

| Offset | Name    | Access | Bits    | Description |
|--------|---------|--------|---------|-------------|
| 0x0    | STATUS  | RO     | [0]     | `tx_busy` — 1 while a byte is being shifted out |
|        |         |        | [1]     | `rx_valid` — 1 when a received byte is waiting in RXDATA |
|        |         |        | [2]     | `framing_err` — set (sticky, alongside the byte in RXDATA) if the last frame's stop bit wasn't 1 |
| 0x4    | TXDATA  | WO     | [7:0]   | Write a byte here to send it. Ignored while `tx_busy` — check STATUS first. |
| 0x8    | RXDATA  | RO     | [7:0]   | Last received byte. Reading this clears `rx_valid`. |
| 0xC    | BAUDDIV | RW     | [15:0]  | Baud divisor: `div = clk_freq / (baud_rate * 16)`. Reset value is 1 — software must configure this before use. |

## Typical software sequence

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

## Notes

- `tx_busy` gating on TXDATA writes is left to software (matches many
  small real UART peripherals) — writing while busy is not blocked in
  hardware and will corrupt the in-flight frame.
- No interrupt output; this is a polled peripheral. An IRQ line
  (e.g. `irq = rx_valid`) would be a natural extension.
