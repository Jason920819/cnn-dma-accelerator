// Single-cycle, word-aligned MMIO port. Reads are combinational.
// Done and error are sticky and clear on a newly accepted launch.
module command_regs (
    input logic clk, rst_n, wr,
    input logic [4:0] addr,
    input logic [31:0] wdata,
    output logic [31:0] rdata,
    input logic busy, done, error,
    output logic start,
    output logic [31:0] src_base, weight_base, dst_base,
    output logic [15:0] frames,
    output logic irq
);
    logic fault;
    always_comb begin
        case (addr)
            0: rdata=src_base;
            4: rdata=weight_base;
            8: rdata=dst_base;
            12: rdata={16'b0,frames};
            16: rdata={29'b0,fault,irq,busy|start};
            default: rdata=0;
        endcase
    end
    always_ff @(posedge clk) begin
        start<=0;
        if (!rst_n) begin
            src_base<=0; weight_base<=0; dst_base<=0; frames<=0;
            irq<=0; fault<=0;
        end else begin
            if (done) begin irq<=1; fault<=error; end
            if (wr && !busy && !start) case (addr)
                0: src_base<=wdata;
                4: weight_base<=wdata;
                8: dst_base<=wdata;
                12: frames<=wdata[15:0];
                16: if (wdata[0]) begin start<=1; irq<=0; fault<=0; end
                default: ;
            endcase
        end
    end
endmodule
