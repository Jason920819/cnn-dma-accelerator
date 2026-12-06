// Submit one descriptor per valid/ready handshake. Completion pulses stay in FIFO order.
module queued_accel #(parameter IDLE_CYCLES=16, MACS=1, RESIDUAL=0) (
    input wire clk, rst_n, submit_valid,
    output wire submit_ready,
    input wire [31:0] src_base, weight_base, dst_base,
    input wire [15:0] frames,
    input wire test_start, power_good, gate_test,
    output wire test_ready, testing, test_done, failed, repaired,
    output wire [2:0] bad_entry,
    output wire [3:0] count,
    output wire power_enable, isolate, corrected_event, done, error,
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
    wire [111:0] descriptor;
    wire pending, awake, initialize, dma_busy, dma_done, dma_error;
    wire correctable, uncorrectable;
    // Leave one completion cycle between commands, including rejected ones.
    reg rejected;
    wire can_pop=awake && !dma_busy && !dma_done && !rejected;
    wire consume=can_pop && pending;
    assign corrected_event=consume && correctable;
    assign done=dma_done || rejected;
    assign error=rejected || (dma_done && dma_error);
    always @(posedge clk) rejected<=rst_n && consume && uncorrectable;

    descriptor_queue queue(.clk,.rst_n,.push_valid(submit_valid),.push_ready(submit_ready),
        .push_data({src_base,weight_base,dst_base,frames}),.pop_ready(can_pop),
        .pop_valid(pending),.pop_data(descriptor),.corrected(correctable),.uncorrectable,
        .test_start,.engine_idle(!dma_busy && !done),.test_ready,.testing,.test_done,
        .failed,.repaired,.bad_entry,.count);
    compute_power #(.IDLE_CYCLES(IDLE_CYCLES)) power(.clk,.rst_n,
        .work_pending(pending || dma_busy || dma_done),.power_good,.power_enable,
        .isolate,.initialize,.awake);
    cnn_dma_core #(.GATED(1),.MACS(MACS),.RESIDUAL(RESIDUAL)) core(.clk,.rst_n,.start(consume && !uncorrectable),
        .src_base(descriptor[111:80]),.weight_base(descriptor[79:48]),
        .dst_base(descriptor[47:16]),.frames(descriptor[15:0]),
        .busy(dma_busy),.done(dma_done),.error(dma_error),.*);
endmodule
