// Exhaust all one- and two-bit fault locations in one encoded descriptor.
module tb_queue_ecc;
    bit clk;
    always #5 clk=!clk;
    logic rst_n=0, push_valid=0, pop_ready=0, test_start=0, engine_idle=1;
    logic [111:0] push_data=112'h76543210_fedcba98_13579bdf_0246;
    wire [111:0] pop_data;
    wire push_ready,pop_valid,corrected,uncorrectable,test_ready;
    wire testing,test_done,failed,repaired;
    wire [2:0] bad_entry;
    wire [3:0] count;
    descriptor_queue dut(.*);
    reg [119:0] original;
    initial begin
        repeat(3) @(negedge clk);
        rst_n=1; push_valid=1; @(negedge clk); push_valid=0;
        original=dut.storage[0];
        if (!pop_valid || corrected || uncorrectable || pop_data!==push_data)
            $fatal(1,"Unexpected clean decode");
        for(integer a=0;a<120;a++) begin
            dut.storage[0]=original ^ (120'd1<<a);
            #1;
            if (corrected!==1 || uncorrectable!==0 || pop_data!==push_data)
                $fatal(1,"Single-bit correction failed at bit %0d",a);
            for(integer b=a+1;b<120;b++) begin
                dut.storage[0]=original ^ (120'd1<<a) ^ (120'd1<<b);
                #1;
                if (uncorrectable!==1 || corrected!==0)
                    $fatal(1,"Double-bit detection failed at bits %0d,%0d",a,b);
            end
        end
        $display("PASS SECDED: 120 single-bit corrections and 7140 double-bit detections");
        $finish;
    end
endmodule
