# Residual image classifier

Set RESIDUAL=1 at elaboration on queued_accel, cnn_dma, or sram_accel. MACS
selects 1, 3, or 9 parallel signed multipliers. Every descriptor still names
a weight page, source page, destination page and frame count. The original
single-layer format remains the default. The network shape is fixed in RTL;
weights are supplied by software and loaded once per batch.

| Operation | Output | Integer convention |
| --- | --- | --- |
| Stem, same-padded 3x3 | 4x8x8 | Accumulate, floor divide by 8, clamp to [0,127] |
| Branch conv1, same-padded 3x3 | 4x8x8 | Sum over all four input channels, divide and clamp as above |
| Branch conv2 plus skip | 4x8x8 | Floor divide wide branch sum by 8, add stem byte, clamp to [0,127] |
| MaxPool, 2x2 stride 2 | 4x4x4 | Unsigned maximum after ReLU |
| Global average | 4 | Sum sixteen pooled values per channel, floor divide by 16 |
| Linear head | 4 | Four signed 32-bit scores, host argmax |

The model is bias-free. Each convolution uses stride one and zero padding.
Feature storage is channel-major, with row-major pixels inside each plane.
Two local 256-byte arrays hold the skip and hidden activations. Conv2 reads
only the hidden map and the current skip byte, allowing safe in-place residual
writeback. Pooling and GAP are streamed together. One shared MAC group handles
the three convolutions and the head. The classifier accumulates across input
channels; the single-layer engine's pipelined latency does not apply here.

## Page layout

Input: 64 signed image bytes per 4 KiB page. Output: four little-endian signed
32-bit scores per page. On AXI, one model load takes 43 full 64-bit beats,
one image takes eight, and one result takes two. Unused final weight bytes are
ignored. Keep pages disjoint and 4 KiB aligned.

| Weight byte offset | Block | Storage order |
| ---: | --- | --- |
| 0 | 36 stem coefficients | output channel, input channel, row, column |
| 36 | 144 conv1 coefficients | same |
| 180 | 144 conv2 coefficients | same |
| 324 | 16 head coefficients | class, input channel |

## Reproduce

Run `make classifier MACS=3` (or 1 or 9) with Python, Icarus and Yosys.
The generator builds synthetic horizontal, vertical and diagonal strokes from
scratch. The four-class demonstration uses hand-designed orientation filters;
the nonzero residual branches pass per-channel features and the head reads
their averages. Separate dense signed-weight vectors exercise arbitrary
cross-channel mixing. No training dataset or course materials are required.
Change weight bytes to run your own compatible quantized network.

The layer checker compares stem, hidden, scaled branch, post-add activation,
pool and GAP values with Python. The AXI scoreboard checks the four scores
and destination address. Other cases include a zero residual branch (identity)
and signed endpoint weights. A separate 19-frame scenario tests queue wrap,
fault correction, rejected commands and wakeup with real classification
traffic. Generic synthesis checks the queued classifier top. Previously
published GDS and post-route measurements cover the single-layer engines.
