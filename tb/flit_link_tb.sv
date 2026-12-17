`timescale 1ns/1ps
`default_nettype none

module flit_link_tb;
    parameter REGISTER_READY = 1'b0;
    localparam integer WIDTH = 64;
    localparam integer TOTAL = 300;
    localparam integer A_TO_B = 0, B_TO_A = 1;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    // Index means direction, including for the RX wires.
    reg [1:0] tx_valid = 0, rx_ready = 0;
    reg [WIDTH-1:0] tx_data [0:1];
    wire [1:0] tx_ready, rx_valid;
    wire [WIDTH-1:0] rx_data [0:1];
    flit_link #(.WIDTH(WIDTH)
`ifndef BASELINE_REPRO
        , .REGISTER_READY(REGISTER_READY)
`endif
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .a_tx_valid(tx_valid[A_TO_B]), .a_tx_ready(tx_ready[A_TO_B]), .a_tx_data(tx_data[A_TO_B]),
        .b_rx_valid(rx_valid[A_TO_B]), .b_rx_ready(rx_ready[A_TO_B]), .b_rx_data(rx_data[A_TO_B]),
        .b_tx_valid(tx_valid[B_TO_A]), .b_tx_ready(tx_ready[B_TO_A]), .b_tx_data(tx_data[B_TO_A]),
        .a_rx_valid(rx_valid[B_TO_A]), .a_rx_ready(rx_ready[B_TO_A]), .a_rx_data(rx_data[B_TO_A])
    );

    reg [WIDTH-1:0] expected [0:1][0:TOTAL+1];
    reg [WIDTH-1:0] previous_rx [0:1];
    reg [1:0] stalled = 0, accepted = 0;
    integer sent[0:1], received[0:1], stalls[0:1], refills[0:1];
    integer both_directions = 0, d, cycle;
    integer seed = 1;
    reg [31:0] rng;

    function automatic [31:0] next_random(input [31:0] value);
        reg [31:0] x;
        begin
            x = value ^ (value << 13);
            x = x ^ (x >> 17);
            next_random = x ^ (x << 5);
        end
    endfunction

    // Sample before the DUT's nonblocking updates; reject ghost flits
    // even when the sink isn't ready to accept them.
    always @(posedge clk) begin : scoreboard
        integer lane;
        reg popped;
        if (!rst_n) begin
            accepted = 0;
            stalled = 0;
            both_directions = 0;
            for (lane = 0; lane < 2; lane = lane + 1) begin
                sent[lane] = 0;
                received[lane] = 0;
                stalls[lane] = 0;
                refills[lane] = 0;
            end
        end else begin
            for (lane = 0; lane < 2; lane = lane + 1) begin
                if ((^{tx_ready[lane], rx_valid[lane]}) === 1'bx)
                    $fatal(1, "Unknown handshake lane=%0d", lane);
                if (stalled[lane] && (!rx_valid[lane] || rx_data[lane] !== previous_rx[lane]))
                    $fatal(1, "Payload changed under backpressure lane=%0d", lane);
                popped = rx_valid[lane] && rx_ready[lane];
                if (rx_valid[lane] && received[lane] >= sent[lane])
                    $fatal(1, "Unexpected output lane=%0d", lane);
                if (popped) begin
                    if (rx_data[lane] !== expected[lane][received[lane]])
                        $fatal(1, "Payload mismatch lane=%0d sequence=%0d expected=%h got=%h",
                            lane, received[lane], expected[lane][received[lane]], rx_data[lane]);
                    received[lane] = received[lane] + 1;
                end
                stalled[lane] = rx_valid[lane] && !rx_ready[lane];
                if (stalled[lane]) begin
                    stalls[lane] = stalls[lane] + 1;
                    previous_rx[lane] = rx_data[lane];
                end
                accepted[lane] = tx_valid[lane] && tx_ready[lane];
                if (accepted[lane]) begin
                    if (sent[lane] > TOTAL+1) $fatal(1, "Scoreboard capacity exceeded");
                    expected[lane][sent[lane]] = tx_data[lane];
                    sent[lane] = sent[lane] + 1;
                    if (popped) refills[lane] = refills[lane] + 1;
                end
            end
            if (&accepted) both_directions = both_directions + 1;
        end
    end

    initial begin
        tx_data[A_TO_B] = 64'hABCD;
        tx_data[B_TO_A] = 64'hDCBA;
        if ($value$plusargs("seed=%d", seed) && seed == 0)
            $fatal(1, "Use a nonzero xorshift seed");
        rng = seed;
        repeat (2) @(negedge clk);
        rst_n = 1;
        tx_valid = '1; // Fill both directions without allowing either to drain.
        @(negedge clk);
        if (REGISTER_READY) begin
            if (rx_valid !== 2'b11 || tx_ready !== 2'b11)
                $fatal(1, "Registered-ready link must offer a second slot");
            tx_data[A_TO_B] = 64'hCDEF;
            tx_data[B_TO_A] = 64'hFEDC;
            @(negedge clk);
            // Even with downstream ready high, a full link may not assert
            // upstream ready before a clock edge frees an entry.
            rx_ready = '1;
            #1;
            if (tx_ready !== 2'b00 || rx_valid !== 2'b11 ||
                rx_data[A_TO_B] !== 64'hABCD || rx_data[B_TO_A] !== 64'hDCBA)
                $fatal(1, "Full registered-ready link has a ready path or lost the head flit");
            rx_ready = '0;
        end
        tx_valid = '0;
        if (rx_valid !== 2'b11 || tx_ready !== 2'b00)
            $fatal(1, "Expected both slots to hold a pending flit");
        rst_n = 0;
        repeat (2) @(negedge clk);
        if (rx_valid !== 2'b00 || tx_ready !== 2'b00)
            $fatal(1, "Handshakes should be inactive while in reset");
        rst_n = 1;
        #1;
        if (rx_valid !== 2'b00) $fatal(1, "Reset must discard pending flits");

        // Refill, then pulse reset entirely between rising clock edges.
        // The previous long reset cannot distinguish synchronous reset logic.
        tx_valid = '1;
        @(negedge clk);
        tx_valid = '0;
        if (rx_valid !== 2'b11)
            $fatal(1, "Async reset test did not fill both slots");
        #1 rst_n = 0;
        #1;
        if (rx_valid !== 2'b00 || tx_ready !== 2'b00)
            $fatal(1, "Handshakes should gate during a subcycle reset");
        #1 rst_n = 1;
        #1;
        if (rx_valid !== 2'b00 || tx_ready !== 2'b11)
            $fatal(1, "Subcycle reset must discard pending flits");

        // Reset occurred without a rising edge, so clear the testbench
        // scoreboard independently before issuing the randomized workload.
        sent[A_TO_B] = 0;
        sent[B_TO_A] = 0;
        received[A_TO_B] = 0;
        received[B_TO_A] = 0;
        accepted = 0;
        stalled = 0;
        both_directions = 0;

        for (cycle = 0; cycle < 5000; cycle = cycle + 1) begin
            @(negedge clk);
            for (d = 0; d < 2; d = d + 1) begin
                rng = next_random(rng);
                rx_ready[d] = rng[0] || rng[4];
                if (!tx_valid[d] || accepted[d]) begin
                    rng = next_random(rng);
                    tx_valid[d] = (sent[d] < TOTAL) && (rng[2] || rng[7]);
                    tx_data[d] = {d[0], sent[d][30:0], rng};
                end
            end
            if (received[A_TO_B] == TOTAL && received[B_TO_A] == TOTAL) begin
                tx_valid = 0;
                rx_ready = '1;
                repeat (4) @(negedge clk); // Catch duplicates after drain.
                for (d = 0; d < 2; d = d + 1) begin
                    if (stalls[d] == 0 || refills[d] == 0 || sent[d] != TOTAL)
                        $fatal(1, "Coverage hole lane=%0d", d);
                end
                if (both_directions == 0) $fatal(1, "No concurrent traffic");
                $display("PASS registered_ready=%0d seed=%0d flits=%0d/%0d stalls=%0d/%0d drain_refill=%0d/%0d concurrent=%0d reset_flush=both async_subcycle=pass",
                    REGISTER_READY, seed, received[0], received[1], stalls[0], stalls[1], refills[0], refills[1], both_directions);
                $finish;
            end
        end
        $fatal(1, "Timeout seed=%0d sent=%0d/%0d received=%0d/%0d",
            seed, sent[0], sent[1], received[0], received[1]);
    end
endmodule

`default_nettype wire
