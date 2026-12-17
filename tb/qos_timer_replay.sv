`timescale 1ns/1ps

// System-level disable/re-enable is represented here only by an empty,
// quiescent buffer with preserved core reset state and a new resolution.
module qos_timer_replay;
    logic clk = 0;
    always #5 clk = !clk;
    logic rst_n = 0, push = 0, pop = 0;
    logic [15:0] payload_in, payload_out;
    logic [15:0] resolution, threshold = 3;
    logic [1:0] priority_out;
    wire ready, valid;
    integer failures = 0;

`ifdef USE_PUBLIC_AOU
    AOU_TX_QOS_BUFFER dut (
        .I_CLK(clk), .I_RESETN(rst_n), .I_SDATA(payload_in),
        .I_TRANS_QOS(2'b01), .I_SVALID(push), .O_SREADY(ready),
        .O_MDATA(payload_out), .O_TRANS_QOS(priority_out),
        .I_MREADY(pop), .O_MVALID(valid),
        .I_PRIOR_TIMER_TIMER_RESOLUTION(resolution),
        .I_PRIOR_TIMER_TIMER_THRESHOLD(threshold)
    );
`else
    // Original single-entry teaching model; no upstream RTL is vendored.
    logic [15:0] prescale, age;
    logic occupied;
    assign ready = !occupied;
    assign valid = occupied;
    assign priority_out = age >= threshold ? 2'b11 : 2'b01;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            occupied <= 0;
            prescale <= 0;
            age <= 0;
            payload_out <= 0;
        end else if (occupied) begin
`ifdef LEGACY_EQUALITY
            if (prescale == resolution) begin
`else
            if (prescale >= resolution) begin
`endif
                prescale <= 0;
                if (age < threshold) age <= age + 16'd1;
            end else prescale <= prescale + 16'd1;
            if (pop) occupied <= 0;
        end else if (push) begin
            occupied <= 1;
            age <= 0;
            payload_out <= payload_in;
        end
    end
`endif

    task automatic tick;
        @(negedge clk);
    endtask

    task automatic enqueue(input logic [15:0] payload);
        if (!ready) $fatal(1, "unexpected enqueue backpressure");
        payload_in = payload;
        push = 1;
        tick();
        push = 0;
        if (!valid || payload_out !== payload || priority_out !== 2'b01)
            $fatal(1, "enqueue result was not a valid Low flit");
    endtask

    task automatic drain;
        pop = 1;
        tick();
        pop = 0;
        if (valid) $fatal(1, "expected buffer to be empty after drain");
    endtask

    task automatic trial(input integer occupied_clocks,
                         input logic [15:0] new_resolution,
                         input integer expected);
        integer elapsed;
        integer bound;
        rst_n = 0;
        resolution = 30;
        tick();
        tick();
        rst_n = 1;
        if (occupied_clocks > 0) begin
            enqueue(16'h1234);
            repeat (occupied_clocks - 1) tick();
            drain(); // Included in occupied_clocks.
        end
        repeat (8) tick();
        resolution = new_resolution;
        tick();
        enqueue(16'hABCD);

        bound = 3 * (int'(new_resolution) + 1);
        elapsed = 0;
        while ((priority_out !== 2'b11) && (elapsed <= bound)) begin
            tick();
            elapsed++;
            if (!valid || payload_out !== 16'hABCD)
                $fatal(1, "pending flit changed under backpressure");
        end
        if ((priority_out !== 2'b11) || (elapsed != expected)) begin
            failures++;
            $display("MISMATCH occupied=%0d resolution=%0d expected=%0d bound=%0d observed=%0d qos=%b",
                     occupied_clocks, new_resolution, expected, bound, elapsed, priority_out);
        end else
            $display("PASS occupied=%0d resolution=%0d promotion=%0d bound=%0d",
                     occupied_clocks, new_resolution, elapsed, bound);
        drain();
    endtask

    initial begin
        tick();
        trial(0, 0, 3); // Reset control.
        trial(5, 5, 13); // Held count equals new resolution.
        trial(1, 0, 3); // Shortest failing reduction.
        trial(5, 4, 11); // Nonzero resolution reduction.
        if (failures != 0) $fatal(1, "QoS promotion regression: %0d failed cases", failures);
        $finish;
    end
endmodule
