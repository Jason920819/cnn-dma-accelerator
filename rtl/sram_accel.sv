// Native dual-port synchronous system SRAM integration. Addresses index 64-bit words.
// The SRAM returns read data on the cycle following read_enable.
module sram_accel #(parameter MACS=1, RESIDUAL=0) (
    input logic clk, rst_n, start,
    input logic [31:0] src_base, weight_base, dst_base,
    input logic [15:0] frames,
    output logic busy, done, error,
    output logic read_enable, write_enable,
    output logic [28:0] read_address, write_address,
    input logic [63:0] read_data,
    output logic [63:0] write_data
);
    logic arvalid, rvalid, rready, awvalid, wvalid, bvalid, bready;
    logic [31:0] araddr, awaddr;
    wire arready = !rvalid;
    wire awready = wvalid && !bvalid;
    wire wready = awvalid && !bvalid;
    assign read_enable = arvalid && arready;
    assign read_address = araddr[31:3];
    assign write_enable = awvalid && awready;
    assign write_address = awaddr[31:3];
    always_ff @(posedge clk) begin
        if (!rst_n) begin rvalid <= 0; bvalid <= 0; end
        else begin
            if (rvalid && rready) rvalid <= 0;
            if (read_enable) rvalid <= 1;
            if (bvalid && bready) bvalid <= 0;
            if (write_enable) bvalid <= 1;
        end
    end
    cnn_dma #(.BURST(0), .OVERLAP(0), .MACS(MACS),.RESIDUAL(RESIDUAL)) accelerator (
        .clk,.rst_n,.start,.src_base,.weight_base,.dst_base,.frames,.busy,.done,.error,
        .arvalid,.arready,.araddr,.arlen(),.arsize(),.arburst(),
        .rvalid,.rready,.rdata(read_data),.rlast(1'b1),.rresp(2'b00),
        .awvalid,.awready,.awaddr,.awlen(),.awsize(),.awburst(),
        .wvalid,.wready,.wdata(write_data),.wstrb(),.wlast(),
        .bvalid,.bready,.bresp(2'b00)
    );
endmodule
