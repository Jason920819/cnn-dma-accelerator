// Eight logical entries share one physical spare. Each descriptor is one
// extended Hamming word: 112 data bits, seven position bits and overall parity.
module descriptor_queue (
    input wire clk, rst_n, push_valid, pop_ready,
    input wire [111:0] push_data,
    output wire push_ready, pop_valid,
    output reg [111:0] pop_data,
    output wire corrected, uncorrectable,
    input wire test_start, engine_idle,
    output wire test_ready,
    output reg testing, test_done, failed, repaired,
    output reg [2:0] bad_entry,
    output reg [3:0] count
);
    reg [119:0] storage [0:8];
    reg [2:0] head, tail;
    function automatic [3:0] physical(input [2:0] logical);
        physical = repaired && logical == bad_entry ? 4'd8 : {1'b0,logical};
    endfunction
    function automatic [119:0] encode(input [111:0] data);
        reg [119:0] word_bits;
        reg [6:0] position_sum;
        integer index;
        begin
            word_bits=0; position_sum=0; index=0;
            for(integer p=1;p<=119;p=p+1) begin
                if ((p & (p-1)) != 0) begin
                    word_bits[p-1]=data[index];
                    if (data[index]) position_sum=position_sum ^ p;
                    index=index+1;
                end
            end
            for(integer k=0;k<7;k=k+1) word_bits[(1<<k)-1]=position_sum[k];
            word_bits[119]=^word_bits[118:0];
            encode=word_bits;
        end
    endfunction
    wire [119:0] raw_head=storage[physical(head)];
    reg [6:0] syndrome;
    integer index;
    always @* begin
        syndrome=0;
        for(integer p=1;p<=119;p=p+1)
            if(raw_head[p-1]) syndrome=syndrome ^ p;
        index=0;
        for(integer p=1;p<=119;p=p+1)
            if ((p & (p-1)) != 0) begin
                pop_data[index]=raw_head[p-1] ^ (syndrome==p && (^raw_head));
                index=index+1;
            end
    end
    assign pop_valid=count!=0 && !testing && !failed;
    assign corrected=pop_valid && (^raw_head) && syndrome<=119;
    assign uncorrectable=pop_valid && syndrome!=0 && (!(^raw_head) || syndrome>119);
    assign test_ready=!testing && count==0 && engine_idle;
    assign push_ready=count<8 && !testing && !failed && !(test_start && test_ready);
    wire push=push_ready && push_valid;
    wire pop=pop_ready && pop_valid;

    // March C-: w0, up(r0,w1), up(r1,w0), down(r0,w1), down(r1,w0), r0.
    // Read the raw array so ECC cannot hide a permanent defect.
    reg [2:0] phase;
    reg [3:0] step_index;
    reg [8:0] defects;
    reg retest;
    wire [3:0] limit=retest ? 7 : 8;
    wire [3:0] slot=(phase==3 || phase==4) ? limit-step_index : step_index;
    wire [3:0] address=retest ? physical(slot[2:0]) : slot;
    wire expect_one=phase==2 || phase==4;
    wire mismatch=phase!=0 && storage[address]!={120{expect_one}};
    wire [8:0] found=defects | (mismatch ? (9'd1<<address) : 9'd0);
    wire multiple=(found & (found-1'b1))!=0;
    always @(posedge clk) begin
        test_done<=0;
        if(!rst_n) begin
            count<=0; head<=0; tail<=0; testing<=0; failed<=0;
            repaired<=0; bad_entry<=0; test_done<=0;
        end else if(test_ready && test_start) begin
            testing<=1; phase<=0; step_index<=0; defects<=0; retest<=0;
            failed<=0; repaired<=0;
        end else if(testing) begin
            if(phase!=5) storage[address]<={120{phase==1 || phase==3}};
            defects<=found;
            if(step_index!=limit) step_index<=step_index+1'b1;
            else begin
                step_index<=0;
                if(phase!=5) phase<=phase+1'b1;
                else if(!retest && !multiple && |found[7:0]) begin
                    for(integer i=0;i<8;i=i+1) if(found[i]) bad_entry<=i;
                    repaired<=1; retest<=1; defects<=0; phase<=0;
                end else begin
                    failed<=retest ? (|found) : multiple;
                    testing<=0; test_done<=1;
                end
            end
        end else begin
            if(push) begin storage[physical(tail)]<=encode(push_data); tail<=tail+1'b1; end
            if(pop) head<=head+1'b1;
            case ({push,pop})
                2'b10: count<=count+1'b1;
                2'b01: count<=count-1'b1;
                default: ;
            endcase
        end
    end
endmodule
