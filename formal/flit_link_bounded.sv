`default_nettype none
module flit_link_bounded #(parameter integer WIDTH = 64) (
    input wire clk, rst_n,
    input wire a_tx_valid, b_tx_valid, a_rx_ready, b_rx_ready,
    input wire [WIDTH-1:0] a_tx_data, b_tx_data,
    output wire mismatch
);
    wire a_tx_ready, b_tx_ready, a_rx_valid, b_rx_valid;
    wire [WIDTH-1:0] a_rx_data, b_rx_data;
    flit_link #(.WIDTH(WIDTH)) dut (.*);

    wire ab_bad, ba_bad;
    queue_scoreboard #(.WIDTH(WIDTH)) ab(clk, rst_n, a_tx_valid, a_tx_data, a_tx_ready,
                       b_rx_ready, b_rx_valid, b_rx_data, ab_bad);
    queue_scoreboard #(.WIDTH(WIDTH)) ba(clk, rst_n, b_tx_valid, b_tx_data, b_tx_ready,
                       a_rx_ready, a_rx_valid, a_rx_data, ba_bad);
    assign mismatch = ab_bad || ba_bad;
endmodule

module queue_scoreboard #(parameter integer WIDTH = 64) (
    input wire clk, rst_n, source_valid,
    input wire [WIDTH-1:0] source_data,
    input wire source_ready, sink_ready, sink_valid,
    input wire [WIDTH-1:0] sink_data,
    output wire mismatch
);
    reg pending;
    reg [WIDTH-1:0] oldest;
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
