# CNN DMA accelerator

An independent SystemVerilog inference subsystem with a signed INT8 convolution engine, an AXI4 burst DMA, and two image buffers. All kernels, images, and expected outputs are generated locally. The default mode implements one convolution layer. The optional residual classifier adds a three-convolution network, a skip connection, pooling and a four-class linear head. See [network, model layout and verification](docs/residual-classifier.md).

## Run

Use Python 3, GNU Make and Icarus Verilog. Run `make sim` for three frames or `make regression` for signed endpoint vectors and three reproducible seeds across four configurations. Run `make sim TRACE=+trace` to save a waveform in `build/inference.vcd`. Look at the start pulse, read transfers, compute state, final write response and done pulse in that order.

## Interface

Pulse start once while idle. Supply three disjoint 4 KiB-aligned byte addresses and a nonzero frame count. Keep all pages within the 32-bit address space. The accelerator latches the command. Each source page starts with an 8 by 8 row-major signed byte image. One shared kernel page starts with nine signed byte weights followed by seven padding bytes. Each output page receives 36 little-endian signed 32-bit values. The operation is valid 3 by 3 cross-correlation, unit stride, without bias, rounding or saturation.

A 64-bit AXI4 master uses aligned INCR bursts with one outstanding transaction per direction. The kernel takes two read beats, an image eight read beats and an output eighteen write beats. Address and write data can handshake independently. The read controller issues requests, fills alternating banks and publishes each bank after its last beat. The default single-lane engine scans the selected bank and emits one result every nine clocks. The bank is released after the write response. Done pulses on completion. Error is sticky until the next accepted command. An erroneous memory response flags the batch and the controller drains the expected transfers. Reset the accelerator and its bus peer together.

## Experiments

Set BURST=0 to issue single-beat AXI transactions. Set OVERLAP=0 to wait for retirement before loading the next image. The testbench reports batch cycles and AR/AW transaction counts. Compare runs with the same seed. The pseudo-random memory inserts backpressure independently on addresses and write data, introduces read gaps and delays write responses. The scoreboard checks every result, write address, length, byte strobe and final transaction count against a separately generated reference. The testbench also checks a zero-length command.

## Scope

The current top has command pins. Integration with a processor and technology-specific physical implementation are separate integration steps. Short test pages trade space for predictable alignment. The design uses register arrays with combinational reads; mapping these to synchronous SRAM macros requires latency-aware changes.

## Native SRAM and synthesis

Run `make sram` for a direct synchronous memory integration. The system-facing pins expose independent word addresses, enables and 64-bit data. A small internal adapter shares the scheduler and datapath with the single-beat configuration. Run `make synth` with Yosys for a technology-independent synthesis and structural check of cnn_dma. Generic cell counts do not establish timing or silicon area.

## Measured batch cycles

Three frames, one kernel load, 108 checked results per run. Measurements come from the first GitHub Actions regression (commit 8d9abe7).

| Seed | Single beat, serial | Single beat, overlap | Burst, serial | Burst, overlap |
| ---: | ---: | ---: | ---: | ---: |
| 429 | 1593 | 1522 | 1168 | 1130 |
| 981 | 1612 | 1529 | 1146 | 1119 |
| 1911 | 1608 | 1543 | 1160 | 1144 |

Burst reduces the batch from 26 to 4 read address transactions and from 54 to 3 write address transactions. Overlap hides only image loading; writeback still serializes retirement. Cycle savings depend on the testbench latency distribution.

## Physical implementation scope

The layout workflow targets the standalone conv_engine datapath on Nangate45 with a 10 ns clock and 1 ns I/O budgets. It records the container digest and archives the final GDS and reports. This block-level experiment excludes DMA, image buffers and external SRAM.

## Command register map

Connect command_regs to either top using the matching command and status pins. The native SRAM regression exercises this interface. Byte offsets 0, 4, 8 and 12 hold the source address, weight address, destination address and frame count. Write bit zero at offset 16 to launch. Read offset 16 for busy (bit 0), sticky done/IRQ (bit 1) and sticky error (bit 2). A new launch clears sticky status. Writes while busy are ignored.

See [the hardware walkthrough](docs/architecture.md) for the block diagram, trace checkpoints and verification coverage.

### Verified layout result

[Physical implementation run](https://github.com/Jason920819/cnn-dma-accelerator/actions/runs/47503957440) completed floorplanning, CTS, detailed routing and GDS merge for conv_engine. OpenROAD reported 1880 square micrometers of design area, 39% utilization and zero final detailed-router violations. The GDS and physical reports are in the run artifact. The container digest used for this result was `openroad/orfs@sha256:fa56ee28b3622d60f41a9265cf65c7c40998aa4702d8cf64ab94eb11e715a417`. The 10 ns constraint is a design target. Detailed-router checks are not foundry signoff.

## Queued low-power system

Use `queued_accel` for protected batch submission. Run `make queued` for an end-to-end fault-injection simulation and generic synthesis. See [queue, repair and power states](docs/queued-system.md) for the interface and fault limits. The original DMA and native SRAM interfaces remain available.

## Compare compute widths

Set the elaboration parameter MACS to 1, 3 or 9 on any accelerator top. Run
`make sim MACS=3` or `make queued MACS=9`. All widths share the same descriptor
format, image layout and Python oracle. Three lanes process a kernel row per
cycle. Nine lanes issue a full window each cycle, then drain two pipeline
stages before completing the frame. The local image register arrays provide
parallel combinational reads; a synchronous SRAM implementation would need
banking or a sliding window. PROFILE reports non-overlapping scheduler cycles
for input readiness, computation and writeback. The remaining batch cycles
cover command acceptance and frame launch. Physical builds compare standalone
engines with the same 10 ns constraint, excluding local operand read muxes.

For three images with bursts, overlap and seed 429, the same 108 outputs require:

| MACs | Input readiness | Compute | Writeback | Total cycles | Speedup at equal clock |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 22 | 972 | 132 | 1130 | 1.00x |
| 3 | 22 | 324 | 133 | 483 | 2.34x |
| 9 | 22 | 114 | 129 | 269 | 4.20x |

The remaining four cycles cover acceptance and launches. The nine-lane core
spends more batch time writing results than computing them in this scenario.

At a common 10 ns target, the routed Nangate45 compute blocks measured:

| MACs | Cell area (um^2) | Worst setup slack (ns) | Worst hold slack (ns) |
| ---: | ---: | ---: | ---: |
| 1 | 1887.00 | 6.547 | 0.041 |
| 3 | 3007.13 | 6.246 | 0.044 |
| 9 | 8002.34 | 7.695 | 0.040 |

All three finished with zero detailed-router violations. The nine-lane core
uses 4.24x the baseline cell area for 4.20x batch speedup in this workload;
the three-lane core uses 1.59x the area for 2.34x speedup. These area ratios
cover the compute blocks only. [RTL regression](https://github.com/Jason920819/cnn-dma-accelerator/actions/runs/47621860873)
and [layout reports and GDS](https://github.com/Jason920819/cnn-dma-accelerator/actions/runs/47621860840).
