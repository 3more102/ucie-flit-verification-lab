`default_nettype none
module flit_link_bounded (
    input wire clk, rst_n,
    input wire a_tx_valid, b_tx_valid, a_rx_ready, b_rx_ready,
    input wire [63:0] a_tx_data, b_tx_data,
    output wire mismatch
);
    wire a_tx_ready, b_tx_ready, a_rx_valid, b_rx_valid;
    wire [63:0] a_rx_data, b_rx_data;
    flit_link dut (.*);

    wire ab_bad, ba_bad;
    queue_scoreboard ab(clk, rst_n, a_tx_valid, a_tx_data, a_tx_ready,
                       b_rx_ready, b_rx_valid, b_rx_data, ab_bad);
    queue_scoreboard ba(clk, rst_n, b_tx_valid, b_tx_data, b_tx_ready,
                       a_rx_ready, a_rx_valid, a_rx_data, ba_bad);
    assign mismatch = ab_bad || ba_bad;
endmodule

module queue_scoreboard (
    input wire clk, rst_n, source_valid,
    input wire [63:0] source_data,
    input wire source_ready, sink_ready, sink_valid,
    input wire [63:0] sink_data,
    output wire mismatch
);
    reg pending;
    reg [63:0] oldest;
    wire take = rst_n && pending && sink_ready;
    wire put = rst_n && source_valid && (!pending || take);

    // Update from reference transactions, not from DUT handshakes.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pending <= 0;
            oldest <= 0;
        end else begin
            case ({put, take})
                2'b01: pending <= 0;
                2'b10, 2'b11: begin
                    pending <= 1;
                    oldest <= source_data;
                end
                default: begin end
            endcase
        end
    end

    assign mismatch = (source_ready != (rst_n && (!pending || take))) ||
                      (sink_valid != (rst_n && pending)) ||
                      (rst_n && pending && (sink_data != oldest));
endmodule
`default_nettype wire
