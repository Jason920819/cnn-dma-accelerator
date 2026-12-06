// One fixed-shape residual network. Feature maps use channel-major order.
// All convolutions share the same signed multiplier lanes and a wide accumulator.
module residual_engine #(parameter MACS=1) (
    input wire clk, rst_n, start,
    input wire [511:0] image,
    input wire [2719:0] parameters_in,
    output wire result_valid, finished,
    output wire [5:0] result_address,
    output wire signed [31:0] result
);
    localparam IDLE=0, STEM=1, CONV1=2, CONV2=3, POOL=4, HEAD=5;
    reg [2:0] stage;
    reg [1:0] channel, input_channel;
    reg [5:0] position;
    reg [3:0] tap;
    reg signed [31:0] accumulator;
    reg [7:0] skip_map [0:255], hidden_map [0:255], averages [0:3];
    wire [7:0] feature_address={channel,position};
    wire last_taps = tap + MACS >= (stage==HEAD ? 4 : 9);
    wire feature_ready = last_taps && (stage==STEM || input_channel==3);
    wire [8:0] kernel_base = stage==STEM ? channel*9 :
                              stage==HEAD ? 324+channel*4 :
                              (stage==CONV1 ? 36 : 180)+(channel*4+input_channel)*9;
    wire signed [15:0] product [0:MACS-1];
    for (genvar lane=0; lane<MACS; lane++) begin : lanes
        wire [4:0] k = tap+lane;
        // Pad the 8x8 feature map with an implicit border of zeroes.
        wire [3:0] row_plus_one = position[5:3]+k/3;
        wire [3:0] col_plus_one = position[2:0]+k%3;
        wire inside_map = row_plus_one>=1 && row_plus_one<=8 &&
                          col_plus_one>=1 && col_plus_one<=8;
        wire [2:0] row = row_plus_one-1'b1, col = col_plus_one-1'b1;
        wire [5:0] offset_in_frame = {row,col};
        wire [7:0] address = {input_channel,offset_in_frame};
        wire [7:0] feature = stage==STEM ? image[offset_in_frame*8 +: 8] :
                             stage==CONV1 ? skip_map[address] : hidden_map[address];
        wire signed [7:0] operand = stage==HEAD ? (k<4 ? averages[k[1:0]] : 8'd0) :
                                     (inside_map ? feature : 8'd0);
        wire [8:0] weight_address = kernel_base+k;
        wire signed [7:0] weight_value = (stage==HEAD && k>=4) ? 8'd0 :
                                         parameters_in[weight_address*8 +: 8];
        assign product[lane] = operand*weight_value;
    end
    reg signed [31:0] dot;
    always @* begin
        dot=accumulator;
        for(integer i=0;i<MACS;i=i+1) dot=dot+product[i];
    end
    wire signed [31:0] scaled = dot >>> 3;
    wire signed [31:0] activated_input = stage==CONV2 ?
        scaled + $signed({1'b0,skip_map[feature_address]}) : scaled;
    wire [7:0] activation = activated_input<0 ? 0 :
                            activated_input>127 ? 127 : activated_input[7:0];

    // The main branch reads hidden_map in CONV2. Each skip byte can therefore
    // be replaced by its residual output immediately after that byte is used.
    wire [7:0] pool_base={channel,position[3:2],1'b0,position[1:0],1'b0};
    function automatic [7:0] larger(input [7:0] a,b);
        larger = a>b ? a : b;
    endfunction
    wire [7:0] pooled=larger(larger(skip_map[pool_base],skip_map[pool_base+1]),
                             larger(skip_map[pool_base+8],skip_map[pool_base+9]));
    reg [11:0] pool_sum;
    wire [11:0] next_pool_sum=pool_sum+pooled;
    assign result_valid=stage==HEAD && last_taps;
    assign result_address=channel;
    assign result=dot;
    assign finished=result_valid && channel==3;

    always @(posedge clk) begin
        if(!rst_n || start) begin
            stage<=rst_n && start ? STEM : IDLE;
            channel<=0; input_channel<=0; position<=0; tap<=0;
            accumulator<=0; pool_sum<=0;
        end else case(stage)
            STEM,CONV1,CONV2: begin
                if(feature_ready) begin
                    if(stage==CONV1) hidden_map[feature_address]<=activation;
                    else skip_map[feature_address]<=activation;
                    accumulator<=0; tap<=0; input_channel<=0;
                    position<=position+1'b1;
                    if(position==63) begin
                        channel<=channel+1'b1;
                        if(channel==3) stage<=stage+1'b1;
                    end
                end else begin
                    accumulator<=dot;
                    if(last_taps) begin tap<=0; input_channel<=input_channel+1'b1; end
                    else tap<=tap+MACS;
                end
            end
            POOL: begin
                if(position==15) begin
                    averages[channel]<=next_pool_sum>>4;
                    pool_sum<=0; position<=0; channel<=channel+1'b1;
                    if(channel==3) stage<=HEAD;
                end else begin position<=position+1'b1; pool_sum<=next_pool_sum; end
            end
            HEAD: begin
                if(last_taps) begin
                    accumulator<=0; tap<=0; channel<=channel+1'b1;
                    if(channel==3) stage<=IDLE;
                end else begin accumulator<=dot; tap<=tap+MACS; end
            end
            default: ;
        endcase
    end
endmodule
