// Reuse the baseline AXI memory and independent image scoreboard.
if (QUEUED) begin : system_test
    logic submit_valid=0, test_start=0, power_good=0, gate_test=0;
    wire submit_ready, test_ready, testing, test_done, failed, repaired;
    wire power_enable, isolate, corrected_event;
    wire [2:0] bad_entry;
    wire [3:0] count;
    queued_accel #(.MACS(MACS),.RESIDUAL(RESIDUAL)) dut(.*);
    integer permanent_faults=1, completions=0, errors=0, fixes=0, gated_edges=0;
    always @(posedge dut.core.engine_clk) gated_edges++;
    always @(posedge clk) begin
        if (done) begin completions++; if(error) errors++; end
        if (corrected_event) fixes++;
        if (rst_n && !power_enable && !isolate) $fatal(1,"Unclamped power domain");
    end
    // A stuck-low physical bit remains low after every functional or test write.
    always @(negedge clk) if (rst_n) begin
        if (permanent_faults>=1) dut.queue.storage[3][0]=0;
        if (permanent_faults>=2) dut.queue.storage[6][0]=0;
    end
    task automatic run_test;
        if(!test_ready) $fatal(1,"Maintenance requested while busy");
        test_start=1; @(negedge clk); test_start=0;
        wait(test_done); @(negedge clk);
    endtask
    task automatic submit(input integer batch);
        // Alternate one-frame and two-frame batches. Each pair covers the oracle once.
        frames=(batch%2)+1;
        src_base=4096+(batch%2)*4096;
        dst_base=16384+((batch/2)*3+batch%2)*4096;
        submit_valid=1;
        while(!submit_ready) @(negedge clk);
        @(negedge clk); submit_valid=0;
    endtask
    initial begin
        repeat(4) @(negedge clk); rst_n=1;
        run_test();
        if(failed || !repaired || bad_entry!=3) $fatal(1,"Missing spare remap");
        // Withhold power_good while the host fills all eight entries.
        for(integer b=0;b<8;b++) submit(b);
        if(submit_ready || count!=8 || arvalid) $fatal(1,"Queue or wake handshake failed");
        // Flip a data bit of the first source address after encoding.
        dut.queue.storage[0][118]=~dut.queue.storage[0][118];
        power_good=1;
        for(integer b=8;b<12;b++) submit(b);
        wait(completions==12); @(negedge clk);
        if(errors || fixes!=1 || words!=18*OUTPUT_WORDS || reads!=30 || writes!=18)
            $fatal(1,"Batch retirement mismatch");
        wait(!power_enable); @(negedge clk); power_good=0;
        // The next head is physical entry four. Flip two data bits before waking up.
        submit(12);
        dut.queue.storage[4][118:117]=~dut.queue.storage[4][118:117];
        power_good=1;
        wait(completions==13); @(negedge clk);
        if(errors!=1 || reads!=30 || writes!=18) $fatal(1,"Corrupted descriptor reached DMA");
        submit(12);
        wait(completions==14); @(negedge clk);
        if(errors!=1 || words!=19*OUTPUT_WORDS || !repaired || gated_edges>=cycles)
            $fatal(1,"Failed wake or post-fault recovery");
        permanent_faults=2;
        run_test();
        if(!failed || submit_ready) $fatal(1,"Spare exhaustion was not contained");
        $display("PASS queue: 19 frames, wrap, SECDED, spare repair, lockout, wake; core edges=%0d system cycles=%0d",
                 gated_edges,cycles);
        $finish;
    end
end
