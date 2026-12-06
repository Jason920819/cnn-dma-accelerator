// Each lane multiplies one signed pixel by its matching kernel weight.
// pixel_address and tap select the first lane in the current group.
module conv_engine #(parameter SIDE = 8, parameter MACS = 1) (
    input logic clk, rst_n, start,
    output logic [$clog2(SIDE*SIDE)-1:0] pixel_address,
    output logic [3:0] tap,
    input wire [8*MACS-1:0] pixel, weight,
    output wire result_valid, finished,
    output wire [$clog2((SIDE-2)*(SIDE-2))-1:0] result_address,
    output wire signed [31:0] result
);
    localparam OUT = SIDE - 2;
    localparam ADDRESS_BITS = $clog2(OUT*OUT);
    logic [$clog2(OUT)-1:0] row, col;
    logic running;
    wire last_group = tap == 9-MACS;
    wire last_window = row == OUT-1 && col == OUT-1;
    wire [ADDRESS_BITS-1:0] window_address = row * OUT + col;
    assign pixel_address = (row + tap / 3) * SIDE + col + tap % 3;

    always_ff @(posedge clk) begin
        if (!rst_n || start) begin
            running <= rst_n && start;
            row <= 0;
            col <= 0;
            tap <= 0;
        end else if (running) begin
            if (last_group) begin
                tap <= 0;
                if (col == OUT-1) begin
                    col <= 0;
                    row <= row + 1'b1;
                end else col <= col + 1'b1;
                if (last_window) running <= 0;
            end else tap <= tap + MACS;
        end
    end

    wire signed [15:0] product [0:MACS-1];
    for (genvar lane=0; lane<MACS; lane++) begin : multiply
        assign product[lane] = $signed(pixel[8*lane +: 8]) * $signed(weight[8*lane +: 8]);
    end

    if (MACS == 1 || MACS == 3) begin : accumulate
        logic signed [31:0] accumulator;
        wire signed [17:0] group_sum;
        if (MACS == 1) assign group_sum = product[0];
        else assign group_sum = product[0] + product[1] + product[2];
        assign result = accumulator + group_sum;
        assign result_address = window_address;
        assign result_valid = running && last_group;
        assign finished = result_valid && last_window;
        always_ff @(posedge clk) begin
            if (!rst_n || start || result_valid) accumulator <= 0;
            else if (running) accumulator <= result;
        end
    end else if (MACS == 9) begin : pipeline
        // Stage one registers nine products. Stage two sums each kernel row.
        // Address and valid follow both stages, including the final window.
        logic signed [15:0] products_q [0:8];
        logic signed [17:0] row_sums_q [0:2];
        logic [ADDRESS_BITS-1:0] address_q, address_qq;
        logic valid_q, valid_qq;
        always_ff @(posedge clk) begin
            if (!rst_n || start) begin
                valid_q <= 0;
                valid_qq <= 0;
            end else begin
                valid_q <= running;
                valid_qq <= valid_q;
                if (running) begin
                    address_q <= window_address;
                    for (integer i=0; i<9; i++) products_q[i] <= product[i];
                end
                if (valid_q) begin
                    address_qq <= address_q;
                    for (integer r=0; r<3; r++)
                        row_sums_q[r] <= products_q[3*r] + products_q[3*r+1] + products_q[3*r+2];
                end
            end
        end
        assign result = row_sums_q[0] + row_sums_q[1] + row_sums_q[2];
        assign result_address = address_qq;
        assign result_valid = valid_qq;
        assign finished = valid_qq && address_qq == OUT*OUT-1;
    end else begin : unsupported
        initial $fatal(1, "MACS must be 1, 3 or 9");
    end
endmodule
