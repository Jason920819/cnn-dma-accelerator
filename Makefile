MACS ?= 1
SEED ?= 429
BURST ?= 1
OVERLAP ?= 1
.PHONY: sim regression
sim:
	python3 verification/vectors.py $(SEED) $(VECTORS)
	iverilog -Iverification -g2012 -s tb -Ptb.MACS=$(MACS) -Ptb.BURST=$(BURST) -Ptb.OVERLAP=$(OVERLAP) -o build/sim rtl/*.sv verification/tb.sv
	vvp build/sim +seed=$(SEED) $(TRACE)
regression:
	$(MAKE) sim VECTORS=--extremes
	@set -e; for s in 429 981 1911; do for b in 0 1; do for o in 0 1; do $(MAKE) sim SEED=$$s BURST=$$b OVERLAP=$$o; done; done; done
.PHONY: sram synth
sram:
	python3 verification/vectors.py $(SEED)
	iverilog -Iverification -g2012 -s tb_sram -Ptb_sram.MACS=$(MACS) -o build/sram rtl/*.sv verification/tb_sram.sv
	vvp build/sram
synth:
	mkdir -p build
	yosys -Q -l build/synthesis.log -p 'read_verilog -sv rtl/*.sv; chparam -set MACS $(MACS) cnn_dma; synth -top cnn_dma; check -assert; stat'

.PHONY: queued
queued:
	python3 verification/vectors.py $(SEED)
	iverilog -Iverification -g2012 -s tb -Ptb.MACS=$(MACS) -Ptb.QUEUED=1 -o build/queued rtl/*.sv verification/tb.sv
	vvp build/queued +seed=$(SEED) $(TRACE)
	iverilog -g2012 -s tb_queue_ecc -o build/ecc rtl/descriptor_queue.sv verification/tb_queue_ecc.sv
	vvp build/ecc
	yosys -Q -l build/queued-synthesis.log -p 'read_verilog -sv rtl/*.sv; chparam -set MACS $(MACS) queued_accel; synth -top queued_accel; check -assert; stat'
