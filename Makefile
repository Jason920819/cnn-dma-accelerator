SEED ?= 429
BURST ?= 1
OVERLAP ?= 1
.PHONY: sim regression
sim:
	python3 verification/vectors.py $(SEED)
	iverilog -g2012 -s tb -Ptb.BURST=$(BURST) -Ptb.OVERLAP=$(OVERLAP) -o build/sim rtl/*.sv verification/tb.sv
	vvp build/sim +seed=$(SEED) $(TRACE)
regression:
	@set -e; for s in 429 981 1911; do for b in 0 1; do for o in 0 1; do $(MAKE) sim SEED=$$s BURST=$$b OVERLAP=$$o; done; done; done
