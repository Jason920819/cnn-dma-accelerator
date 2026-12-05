// One signed multiply-accumulate per cycle, valid padding, row-major output.
module conv_engine #(parameter SIDE = 8) (
    input logic clk, rst_n, start,
    output logic [$clog2(SIDE*SIDE)-1:0] pixel_address,
    output logic [3:0] tap,
    input logic signed [7:0] pixel, weight,
    output logic result_valid, finished,
    output logic [$clog2((SIDE-2)*(SIDE-2))-1:0] result_address,
    output logic signed [31:0] result
);
    localparam OUT = SIDE - 2;
    logic [$clog2(OUT)-1:0] row, col;
    logic running;
    logic signed [31:0] accumulator;
    logic signed [15:0] product;
    assign pixel_address = (row + tap / 3) * SIDE + col + tap % 3;
    assign product = pixel * weight;
    assign result = accumulator + product;
    assign result_valid = running && tap == 8;
    assign finished = result_valid && row == OUT-1 && col == OUT-1;
    assign result_address = row * OUT + col;
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin
            running <= rst_n && start;
            row <= 0;
            col <= 0;
            tap <= 0;
            accumulator <= 0;
        end else if (running) begin
            if (result_valid) begin
                accumulator <= 0;
                tap <= 0;
                if (col == OUT-1) begin
                    col <= 0;
                    row <= row + 1'b1;
                end else col <= col + 1'b1;
                if (finished) running <= 0;
            end else begin
                accumulator <= result;
                tap <= tap + 1'b1;
            end
        end
    end
endmodule
