module tb_sram #(parameter MACS=1);
    bit clk;
    always #5 clk=!clk;
    logic rst_n=0, start, busy, done, error;
    logic [31:0] src_base, weight_base, dst_base;
    logic [15:0] frames;
    logic read_enable, write_enable;
    logic [28:0] read_address, write_address;
    logic [63:0] read_data, write_data;
    logic [63:0] memory[0:3583];
    logic [31:0] expected[0:107];
    logic wr=0,irq;
    logic [4:0] addr=0;
    logic [31:0] wdata=0,rdata;
    command_regs regs(.*);
    task automatic store(input logic [4:0] target,input logic [31:0] value);
        addr=target; wdata=value; wr=1; @(negedge clk); wr=0;
    endtask
    int writes=0;
    sram_accel #(.MACS(MACS)) dut(.*);
    always @(posedge clk) begin
        if (read_enable) read_data<=memory[read_address];
        if (write_enable) begin
            if (write_address !== 2048+(writes/18)*512+writes%18)
                $fatal(1,"Unexpected destination word");
            memory[write_address]<=write_data;
            writes<=writes+1;
        end
    end
    initial begin
        $readmemh("build/input.hex",memory,0,2047);
        $readmemh("build/expected.hex",expected);
        repeat(3) @(negedge clk);
        rst_n=1; store(0,4096); store(4,0); store(8,16384); store(12,3); store(16,1);
        wait(irq); @(negedge clk);
        if (rdata!==2 || busy || error || writes!=54) $fatal(1,"SRAM completion mismatch");
        for(int i=0;i<54;i++)
            if(memory[2048+(i/18)*512+i%18] !== {expected[2*i+1],expected[2*i]})
                $fatal(1,"SRAM mismatch at word %0d",i);
        $display("PASS native SRAM results=108");
        $finish;
    end
    initial begin repeat(4000) @(posedge clk); $fatal(1,"Timeout"); end
endmodule
