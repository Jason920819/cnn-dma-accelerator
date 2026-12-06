module tb #(parameter BURST=1, OVERLAP=1, QUEUED=0, MACS=1, RESIDUAL=0);
    localparam OUTPUT_WORDS = RESIDUAL ? 2 : 18;
    localparam BATCH_WORDS = 3*OUTPUT_WORDS;
    localparam SINGLE_READS = RESIDUAL ? 67 : 26;
    bit clk;
    always #5 clk = !clk;
    logic rst_n=0, start=0, busy, done, error;
    logic [15:0] frames=3;
    logic [31:0] src_base=4096, weight_base=0, dst_base=16384;
    logic arvalid,arready,rvalid,rready,rlast,awvalid,awready,wvalid,wready,wlast,bvalid,bready;
    logic [63:0] rdata,wdata;
    logic [31:0] araddr,awaddr;
    logic [7:0] arlen,awlen,wstrb;
    logic [2:0] arsize,awsize;
    logic [1:0] arburst,awburst,rresp=0,bresp=0;
    int compute_cycles=0, input_cycles=0, write_cycles=0;
    if (!QUEUED) begin : baseline
        cnn_dma #(.BURST(BURST),.OVERLAP(OVERLAP),.MACS(MACS),.RESIDUAL(RESIDUAL)) dut(.*);
        always @(posedge clk) if (rst_n && busy) begin
            case (dut.core.job)
                dut.core.WAIT_FRAME: input_cycles++;
                dut.core.COMPUTE: compute_cycles++;
                dut.core.WRITE_TRANSFER, dut.core.WRITE_RESP: write_cycles++;
                default: ;
            endcase
        end
    end
    logic [63:0] memory [0:2047], pending [0:17];
    logic [31:0] expected [0:BATCH_WORDS*2-1];
    int reads=0, writes=0, words=0, cycles=0, read_left=0, read_index;
    int write_count=0, write_len=0, write_address=0, delay_count=0;
    bit have_address=0, have_data=0;
    logic [31:0] random_state=573;
    int seed;
    initial begin
        if ($value$plusargs("seed=%d",seed)) random_state=seed|1;
        if ($test$plusargs("trace")) begin
            $dumpfile("build/inference.vcd"); $dumpvars(0,tb);
        end
        $readmemh("build/input.hex",memory);
        $readmemh("build/expected.hex",expected);
        repeat(3) @(negedge clk);
        if (!QUEUED) begin
        rst_n=1; start=1;
        @(negedge clk); start=0;
        wait(done); @(negedge clk);
        if (error || busy || words != BATCH_WORDS || reads != (BURST ? 4 : SINGLE_READS) ||
            writes != (BURST ? 3 : BATCH_WORDS)) $fatal(1,"Completion/count mismatch");
        $display("PASS burst=%0d overlap=%0d cycles=%0d AR=%0d AW=%0d results=%0d",
                 BURST,OVERLAP,cycles,reads,writes,words*2);
            if (!RESIDUAL && compute_cycles != 3*(324/MACS + (MACS==9 ? 2 : 0)))
                $fatal(1,"Unexpected compute occupancy");
            $display("PROFILE MACS=%0d cycles=%0d input=%0d compute=%0d write=%0d",
                     MACS,cycles,input_cycles,compute_cycles,write_cycles);
        frames=0; start=1; @(negedge clk);
        if (!done || !error || busy) $fatal(1,"Invalid descriptor accepted");
        $finish;
        end
    end
    `include "queued_scenario.svh"
    `include "residual_checks.svh"
    // Capture each stalled transfer and enforce stability through acceptance.
    logic stalled_ar=0, stalled_aw=0, stalled_w=0;
    logic [39:0] previous_ar,previous_aw;
    logic [72:0] previous_w;
    always @(posedge clk) if (rst_n) begin
        if (stalled_ar && (!arvalid || {araddr,arlen} !== previous_ar))
            $fatal(1,"AR payload changed before acceptance");
        if (stalled_aw && (!awvalid || {awaddr,awlen} !== previous_aw))
            $fatal(1,"AW payload changed before acceptance");
        if (stalled_w && (!wvalid || {wdata,wstrb,wlast} !== previous_w))
            $fatal(1,"W payload changed before acceptance");
        stalled_ar<=arvalid && !arready;
        stalled_aw<=awvalid && !awready;
        stalled_w<=wvalid && !wready;
        previous_ar<={araddr,arlen};
        previous_aw<={awaddr,awlen};
        previous_w<={wdata,wstrb,wlast};
    end
    assign arready = !read_left && !rvalid && random_state[2];
    assign awready = !have_address && !bvalid && random_state[4];
    assign wready = !have_data && !bvalid && random_state[6];
    initial begin rvalid=0; bvalid=0; end
    always @(posedge clk) if (rst_n) begin
        cycles <= cycles+1;
        if (cycles>(RESIDUAL ? 500000 : 50000)) $fatal(1,"Timeout");
        random_state <= {random_state[30:0],random_state[31]^random_state[21]^random_state[1]^random_state[0]};
        if (arvalid && arready) begin
            if (arsize!==3 || arburst!==1 || araddr%8 || araddr/8+arlen>=2048)
                $fatal(1,"Invalid read address");
            reads<=reads+1; read_left<=arlen+1; read_index<=araddr/8;
        end
        if (rvalid && rready) rvalid<=0;
        if ((!rvalid || rready) && read_left>0 && random_state[3]) begin
            rvalid<=1; rdata<=memory[read_index]; rlast<=read_left==1;
            read_index<=read_index+1; read_left<=read_left-1;
        end
        if (awvalid && awready) begin
            if (awsize!==3 || awburst!==1 || awaddr%8) $fatal(1,"Invalid write address");
            have_address<=1; write_len<=awlen+1; write_address<=awaddr;
        end
        if (wvalid && wready) begin
            if (write_count>=18 || wstrb!==8'hff) $fatal(1,"Invalid write beat");
            pending[write_count]<=wdata; write_count<=write_count+1;
            if (wlast) have_data<=1;
        end
        if (have_address && have_data && !bvalid) begin
            if (write_len != write_count ||
                write_address != 16384+(words/OUTPUT_WORDS)*4096+(words%OUTPUT_WORDS)*8)
                $fatal(1,"Write address/length mismatch");
            for (int i=0;i<write_count;i++)
                if (pending[i] !== {expected[((words+i)%BATCH_WORDS)*2+1],expected[((words+i)%BATCH_WORDS)*2]})
                    $fatal(1,"Data mismatch at output word %0d",words+i);
            if (delay_count==5) begin
                words<=words+write_count; writes<=writes+1; bvalid<=1;
                delay_count<=0;
            end else delay_count<=delay_count+1;
        end
        if (bvalid && bready) begin
            bvalid<=0; have_address<=0; have_data<=0; write_count<=0;
        end
    end
endmodule
