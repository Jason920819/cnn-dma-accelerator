// Observe the values at the clock edge where the engine commits each layer.
if (RESIDUAL && !QUEUED) begin : layer_scoreboard
    localparam STRIDE=1092; // Four 256-element planes, 64 pooled values and four averages.
    reg signed [31:0] golden [0:3*STRIDE-1];
    integer base=0, checks=0;
    initial $readmemh("build/layers.hex",golden);
    task automatic check(input integer index, input logic signed [31:0] actual);
        if(actual !== golden[base+index])
            $fatal(1,"Layer mismatch frame=%0d trace index=%0d actual=%0d expected=%0d",
                   base/STRIDE,index,actual,golden[base+index]);
        checks++;
    endtask
    `define NET baseline.dut.core.classifier.engine
    always @(posedge clk) if(rst_n) begin
        case (`NET.stage)
            1: if(`NET.feature_ready) check(`NET.feature_address,`NET.activation);
            2: if(`NET.feature_ready) check(256+`NET.feature_address,`NET.activation);
            3: if(`NET.feature_ready) begin
                check(512+`NET.feature_address,`NET.scaled);
                check(768+`NET.feature_address,`NET.activation);
            end
            4: begin
                check(1024+16*`NET.channel+`NET.position,`NET.pooled);
                if(`NET.position==15) check(1088+`NET.channel,`NET.next_pool_sum>>4);
            end
            default: ;
        endcase
        if(`NET.finished) base=base+STRIDE;
    end
    `undef NET
    always @(posedge done) if (!error) begin
        if(checks!=3*STRIDE) $fatal(1,"Incomplete layer trace");
        $display("PASS residual layer checks=%0d", checks);
    end
end
