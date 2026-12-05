# Queue, repair and power states

Submit source, weight, destination and frame count on a submit_valid / submit_ready handshake. Hold all fields stable until accepted. Eight queued descriptors can wait in addition to the job in flight. Each completion pulse retires one submission in order; sample error with done. A correctable event pulses at dispatch. The interface uses the system clock throughout.

## Protection and maintenance

Each 112-bit descriptor has seven Hamming check bits and one overall parity bit. One flipped bit is corrected at consumption. A double-bit error retires with an error before the DMA starts. Consumed entries will be overwritten on reuse. Pointers, the repair map, the voter-free ECC logic and the image memories are outside this protection. Faults of higher multiplicity can alias.

Assert test_start for one handshake with test_ready, after draining the queue and DMA. Maintenance takes priority over simultaneous submission. The destructive test writes and reads the raw 120-bit storage: w0, ascending r0/w1 and r1/w0, descending r0/w1 and r1/w0, then r0. The first pass includes the spare. A sole defective logical row is redirected to physical row eight and a second March pass tests the repaired logical address space. A defective spare alone leaves eight usable rows. Multiple defective rows or a failed retest inhibit submissions. A new maintenance test or system reset clears the lockout. The repair map is volatile; run maintenance again after a system reset. This is a register-array demonstration, without fuse programming or SRAM compiler repair ports.

## Power contract

The FIFO, spare map, DMA and image buffers remain on. After 16 idle clocks the always-on controller clamps the compute island, then drops power_enable. Queued work raises power_enable. The controller waits for synchronous power_good, supplies a reset clock to the compute island, then releases isolation. The external power manager must hold power_good while the island is requested and running. Unplanned supply loss is outside the interface contract.

Only launch, computation and wake initialization require compute clocks. The portable low-phase latch model can be replaced by a library ICG. gate_test forces clocks for test; keep it low in functional operation. Result-valid and finish are qualified at the always-on boundary so stale data cannot commit. The simulation checks behavior at this boundary. A target-specific UPF implementation still needs isolation cells, power switches and power-aware simulation; the existing Nangate45 layout is for the standalone compute engine.

## Integrated experiment

The host fills the queue before power_good arrives, then streams twelve batches of alternating length. The AXI scoreboard checks write addresses and every output. A persistent stuck bit is located and remapped; a transient single-bit error is corrected. After idle shutdown a double-bit error is rejected and a good descriptor still completes. A second defective row exhausts the spare. Clock edges are counted as an activity metric, not a power measurement.

The separate ECC unit test flips every single bit and each distinct pair of bits in a stored descriptor. It checks the corrected payload for all 120 single-bit locations and the uncorrectable flag for all 7,140 pairs.

Drive gate_test only when the compute supply is stable. The functional test leaves it low. Scan insertion, retention flops and silicon leakage characterization are outside this RTL experiment.
