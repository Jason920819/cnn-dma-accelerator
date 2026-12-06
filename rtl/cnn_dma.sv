// AXI4 aligned INCR subset. Each frame occupies one 4 KiB page.
// Source: 64 signed bytes. Weights: 9 signed bytes padded to 16.
// Destination: 36 signed 32-bit accumulators per frame.
module cnn_dma #(parameter BURST = 1, OVERLAP = 1, MACS = 1, RESIDUAL = 0) (
    input logic clk, rst_n, start,
    input logic [31:0] src_base, weight_base, dst_base,
    input logic [15:0] frames,
    output logic busy, done, error,
    output logic arvalid, input logic arready, output logic [31:0] araddr,
    output logic [7:0] arlen, output wire [2:0] arsize, output wire [1:0] arburst,
    input logic rvalid, output logic rready, input logic [63:0] rdata,
    input logic rlast, input logic [1:0] rresp,
    output logic awvalid, input logic awready, output logic [31:0] awaddr,
    output logic [7:0] awlen, output wire [2:0] awsize, output wire [1:0] awburst,
    output logic wvalid, input logic wready, output logic [63:0] wdata,
    output wire [7:0] wstrb, output logic wlast,
    input logic bvalid, output logic bready, input logic [1:0] bresp
);
    cnn_dma_core #(.BURST(BURST),.OVERLAP(OVERLAP),.MACS(MACS),.RESIDUAL(RESIDUAL)) core(.isolate(1'b0),.initialize(1'b0),.gate_test(1'b0),.*);
endmodule
