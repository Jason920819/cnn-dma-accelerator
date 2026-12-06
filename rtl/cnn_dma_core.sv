// AXI4 aligned INCR subset. Each frame occupies one 4 KiB page.
// Source: 64 signed bytes. Weights: 9 signed bytes padded to 16.
// Destination: 36 signed 32-bit accumulators per frame.
module cnn_dma_core #(parameter BURST = 1, OVERLAP = 1, GATED = 0, MACS = 1, RESIDUAL = 0) (
    input wire isolate, initialize, gate_test,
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
    assign arsize = 3;
    assign awsize = 3;
    assign arburst = 1;
    assign awburst = 1;
    assign wstrb = 8'hff;
    localparam WEIGHT_BYTES = RESIDUAL ? 340 : 9;
    localparam KERNEL_LAST = (WEIGHT_BYTES+7)/8-1;
    localparam WRITE_LAST = RESIDUAL ? 1 : 17;
    logic signed [7:0] image [0:1][0:63], weights [0:WEIGHT_BYTES-1];
    logic signed [31:0] results [0:35];
    logic [1:0] full;
    logic [15:0] loaded, retired, count;
    logic [31:0] source, destination, kernel;
    logic loading_kernel;
    logic [5:0] read_beat;
    logic [4:0] write_beat;
    typedef enum logic [1:0] {READ_IDLE, READ_ADDR, READ_DATA} rd_state;
    typedef enum logic [2:0] {WAIT_FRAME, LAUNCH, COMPUTE, WRITE_TRANSFER, WRITE_RESP} job_state;
    rd_state rd;
    job_state job;
    logic [5:0] pixel_address, result_address;
    logic [3:0] tap;
    logic result_valid, finished;
    logic signed [31:0] result;
    logic address_sent, data_sent;
    wire read_end = read_beat == (loading_kernel ? KERNEL_LAST : 7);
    wire write_end = write_beat == WRITE_LAST;
    wire engine_clk;
    if (GATED) begin : low_power
        compute_clock_gate gate(.clk, .enable(initialize || (!isolate && (job==LAUNCH || job==COMPUTE))),
                                .test_enable(gate_test), .gated_clk(engine_clk));
    end else assign engine_clk=clk;
    if (RESIDUAL) begin : classifier
        wire [511:0] frame_data;
        wire [2719:0] weight_data;
        for (genvar i=0;i<64;i++)
            assign frame_data[8*i +: 8]=image[retired[0]][i];
        for (genvar i=0;i<340;i++)
            assign weight_data[8*i +: 8]=weights[i];
        residual_engine #(.MACS(MACS)) engine(.clk(engine_clk),.rst_n(rst_n && !initialize),
            .start(job==LAUNCH),.image(frame_data),.parameters_in(weight_data),
            .result_valid,.finished,.result_address,.result);
    end else begin : single_layer
        // Keep unknown addresses from a sleeping island out of the live memory muxes.
        wire [5:0] safe_pixel_address = isolate ? 0 : pixel_address;
        wire [3:0] safe_tap = isolate ? 0 : tap;
        // The frame buffers are register arrays with parallel read muxes.
        // A group of three reads one row. Nine lanes read three adjacent rows.
        wire [8*MACS-1:0] pixels, coefficients;
        for (genvar lane=0; lane<MACS; lane++) begin : gather
            localparam OFFSET = 8*(lane/3) + lane%3;
            wire [5:0] pixel_index = safe_pixel_address + OFFSET;
            wire [3:0] weight_index = safe_tap + lane;
            assign pixels[8*lane +: 8] = image[retired[0]][pixel_index];
            assign coefficients[8*lane +: 8] = weights[weight_index];
        end
        conv_engine #(.MACS(MACS)) engine (.clk(engine_clk), .rst_n(rst_n && !initialize), .start(job == LAUNCH), .pixel_address,
            .tap, .pixel(pixels), .weight(coefficients),
            .result_valid, .finished, .result_address, .result);
    end
    always_comb begin
        arvalid = rd == READ_ADDR;
        araddr = (loading_kernel ? kernel : source + {4'b0,loaded,12'b0}) + read_beat * 8;
        arlen = BURST ? (loading_kernel ? KERNEL_LAST : 7) : 0;
        rready = rd == READ_DATA;
        awvalid = job == WRITE_TRANSFER && !address_sent;
        awaddr = destination + {4'b0,retired,12'b0} + (BURST ? 0 : write_beat * 8);
        awlen = BURST ? WRITE_LAST : 0;
        wvalid = job == WRITE_TRANSFER && !data_sent;
        wdata = {results[write_beat*2+1], results[write_beat*2]};
        wlast = !BURST || write_end;
        bready = job == WRITE_RESP;
    end
    always_ff @(posedge clk) begin
        done <= 0;
        if (!rst_n) begin
            busy <= 0; done <= 0; error <= 0;
            rd <= READ_IDLE; job <= WAIT_FRAME; full <= 0;
            read_beat <= 0; write_beat <= 0; retired <= 0; loaded <= 0;
            loading_kernel <= 0; address_sent <= 0; data_sent <= 0;
        end else if (!busy && start) begin
            error <= 0;
            if (frames == 0 || |{src_base[11:0],weight_base[11:0],dst_base[11:0]}) begin
                error <= 1; done <= 1;
            end else begin
                busy <= 1; loading_kernel <= 1; rd <= READ_ADDR; job <= WAIT_FRAME;
                full <= 0; source <= src_base; destination <= dst_base; kernel <= weight_base;
                count <= frames; loaded <= 0; retired <= 0; read_beat <= 0; write_beat <= 0;
            end
        end else if (busy) begin
            case (rd)
                READ_IDLE: if (loaded < count && !full[loaded[0]] &&
                        (OVERLAP || loaded == retired)) rd <= READ_ADDR;
                READ_ADDR: if (arready) rd <= READ_DATA;
                READ_DATA: if (rvalid) begin
                    if (rresp != 0 || rlast != (!BURST || read_end)) error <= 1;
                    for (integer lane = 0; lane < 8; lane++) begin
                        if (!loading_kernel)
                            image[loaded[0]][read_beat*8+lane] <= rdata[lane*8 +: 8];
                        else if (read_beat*8+lane < WEIGHT_BYTES)
                            weights[read_beat*8+lane] <= rdata[lane*8 +: 8];
                    end
                    if (read_end) begin
                        read_beat <= 0; rd <= READ_IDLE;
                        if (loading_kernel) loading_kernel <= 0;
                        else begin full[loaded[0]] <= 1; loaded <= loaded + 1'b1; end
                    end else begin
                        read_beat <= read_beat + 1'b1;
                        if (!BURST) rd <= READ_ADDR;
                    end
                end
                default: rd <= READ_IDLE;
            endcase
            case (job)
                WAIT_FRAME: if (full[retired[0]]) job <= LAUNCH;
                LAUNCH: job <= COMPUTE;
                COMPUTE: begin
                    if (!isolate && result_valid) results[result_address] <= result;
                    if (!isolate && finished) begin
                        job <= WRITE_TRANSFER; write_beat <= 0;
                        address_sent <= 0; data_sent <= 0;
                    end
                end
                WRITE_TRANSFER: begin
                    if (awvalid && awready) address_sent <= 1;
                    if (wvalid && wready) begin
                        if (wlast) data_sent <= 1;
                        else write_beat <= write_beat + 1'b1;
                    end
                    if ((address_sent || awready) && (data_sent || (wvalid && wready && wlast)))
                        job <= WRITE_RESP;
                end
                WRITE_RESP: if (bvalid) begin
                    if (bresp != 0) error <= 1;
                    if (!write_end) begin
                        write_beat <= write_beat + 1'b1;
                        address_sent <= 0; data_sent <= 0; job <= WRITE_TRANSFER;
                    end else begin
                        full[retired[0]] <= 0; retired <= retired + 1'b1; job <= WAIT_FRAME;
                        if (retired + 1 == count) begin busy <= 0; done <= 1; end
                    end
                end
                default: job <= WAIT_FRAME;
            endcase
        end
    end
endmodule
