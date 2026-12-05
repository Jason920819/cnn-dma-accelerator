// Only the MAC island sleeps. The FIFO, DMA and power controller stay awake.
module compute_power #(parameter IDLE_CYCLES=16) (
    input wire clk, rst_n, work_pending, power_good,
    output wire power_enable, isolate, initialize, awake
);
    localparam OFF=0, RAMP=1, INIT=2, ON=3, CLAMP=4;
    reg [2:0] state;
    reg [$clog2(IDLE_CYCLES+1)-1:0] idle_ticks;
    assign power_enable=state!=OFF;
    assign awake=state==ON;
    assign isolate=!awake;
    assign initialize=state==INIT;
    always @(posedge clk) begin
        if(!rst_n) begin state<=OFF; idle_ticks<=0; end
        else case(state)
            OFF: if(work_pending) state<=RAMP;
            RAMP: if(power_good) state<=INIT;
            INIT: state<=ON;
            ON: if(work_pending) idle_ticks<=0;
                else if(idle_ticks==IDLE_CYCLES-1) begin state<=CLAMP; idle_ticks<=0; end
                else idle_ticks<=idle_ticks+1'b1;
            CLAMP: state<=OFF;
            default: state<=OFF;
        endcase
    end
endmodule

// Technology-independent ICG model. The enable is held during the high phase.
// Replace this wrapper with the target library clock gate for implementation.
module compute_clock_gate(input wire clk, enable, test_enable, output wire gated_clk);
    reg held_enable;
    always_latch if(!clk) held_enable <= enable || test_enable;
    assign gated_clk=clk && held_enable;
endmodule
