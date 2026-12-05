# Hardware walkthrough

```mermaid
flowchart TD
    CPU["Host register writes"] --> REG["Command and status registers"]
    REG --> RD["Read DMA"]
    REG --> JOB["Frame scheduler"]
    MEM["System memory"] -->|image and weights| RD
    RD --> BANK["Two local image banks"]
    RD --> K["Shared kernel registers"]
    BANK --> MAC["Signed MAC"]
    K --> MAC
    JOB --> MAC
    MAC --> OUT["36 result words"]
    OUT --> WR["Write DMA"]
    WR --> MEM
    WR -->|last response| REG
```

## Trace checkpoints

1. Command acceptance captures source, destination, kernel and batch length.
2. The first AR request fetches the 16-byte kernel record.
3. Each following 64-byte image fills one bank. A bank becomes readable on the final read-data handshake.
4. A launch resets row, column and tap. The ninth product participates in the output registered by the parent.
5. Two adjacent results share each output beat. AW and W can complete in either order. B retires the transaction.
6. Frame retirement clears the occupied bank. The final frame pulses done, which sets the register interface's IRQ.

For seed 429, compare the 1168-cycle serial burst run with the 1130-cycle overlapping burst run. Both use exactly four AR and three AW transfers. The difference between these runs comes from scheduling, not from a change in transaction count.

## Test coverage and limits

| Behavior | Evidence |
| --- | --- |
| Signed arithmetic and row boundaries | Python sliding-window oracle compared at all 36 positions per frame |
| Bank reuse and kernel reuse | Three frames exercise both banks and wrap to bank zero |
| Read gaps and independent AW/W acceptance | Seeded stall generator with write data buffered independently of address |
| Output order and memory footprint | Write address, beat count, strobe and full data checked |
| Response latency | Write response delayed after accepting data |
| Command programming and completion | SRAM test starts through register writes and inspects sticky IRQ and status |
| Structural consistency | Generic synthesis followed by Yosys check |
| Physical scope | Routed compute block only; storage is outside the physical top |

The implemented subset has one clock, full-width aligned transfers, no transaction IDs and at most one outstanding burst per direction. Shape, stride and precision are fixed in this system. The testbench assumes a protocol-compliant memory. These simulations do not establish full protocol compliance.
