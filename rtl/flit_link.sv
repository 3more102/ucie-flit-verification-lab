`timescale 1ns/1ps
`default_nettype none

// One-entry elastic buffer. A full slot can drain and refill on the same edge.
module flit_pipe #(parameter integer WIDTH = 64) (
    input wire clk, rst_n,
    input wire in_valid,
    input wire [WIDTH-1:0] in_data,
    output wire in_ready,
    output wire out_valid,
    output wire [WIDTH-1:0] out_data,
    input wire out_ready
);
    reg occupied;
    reg [WIDTH-1:0] payload;

    assign in_ready = rst_n && (!occupied || out_ready);
    assign out_valid = rst_n && occupied;
    assign out_data = payload;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            occupied <= 1'b0;
            payload <= {WIDTH{1'b0}};
        end else if (in_ready) begin
            occupied <= in_valid;
            if (in_valid)
                payload <= in_data;
        end
    end
endmodule

// Two-entry elastic buffer. Ready depends only on local state (and reset).
module flit_pipe_registered_ready #(parameter integer WIDTH = 64) (
    input wire clk, rst_n,
    input wire in_valid,
    input wire [WIDTH-1:0] in_data,
    output wire in_ready,
    output wire out_valid,
    output wire [WIDTH-1:0] out_data,
    input wire out_ready
);
    reg [1:0] occupancy;
    reg [WIDTH-1:0] head, tail;

    assign in_ready = rst_n && (occupancy != 2);
    assign out_valid = rst_n && (occupancy != 0);
    assign out_data = head;

    wire push = in_valid && in_ready;
    wire pop = out_valid && out_ready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            occupancy <= 0;
            head <= {WIDTH{1'b0}};
            tail <= {WIDTH{1'b0}};
        end else begin
            case ({push, pop})
                2'b10: begin
                    occupancy <= occupancy + 1'b1;
                    if (occupancy == 0)
                        head <= in_data;
                    else
                        tail <= in_data;
                end
                2'b01: begin
                    occupancy <= occupancy - 1'b1;
                    if (occupancy == 2)
                        head <= tail;
                end
                2'b11: head <= in_data; // Both handshakes imply occupancy == 1.
                default: ;
            endcase
        end
    end
endmodule

// A and B have independent transmit and receive ports on a shared clock.
module flit_link #(
    parameter integer WIDTH = 64,
    parameter REGISTER_READY = 1'b0
) (
    input wire clk, rst_n,
    input wire a_tx_valid,
    input wire [WIDTH-1:0] a_tx_data,
    output wire a_tx_ready,
    output wire a_rx_valid,
    output wire [WIDTH-1:0] a_rx_data,
    input wire a_rx_ready,
    input wire b_tx_valid,
    input wire [WIDTH-1:0] b_tx_data,
    output wire b_tx_ready,
    output wire b_rx_valid,
    output wire [WIDTH-1:0] b_rx_data,
    input wire b_rx_ready
);
    generate
        if (REGISTER_READY) begin : registered_ready
            flit_pipe_registered_ready #(.WIDTH(WIDTH)) a_to_b (
                .clk(clk), .rst_n(rst_n),
                .in_valid(a_tx_valid), .in_ready(a_tx_ready), .in_data(a_tx_data),
                .out_valid(b_rx_valid), .out_ready(b_rx_ready), .out_data(b_rx_data)
            );
            flit_pipe_registered_ready #(.WIDTH(WIDTH)) b_to_a (
                .clk(clk), .rst_n(rst_n),
                .in_valid(b_tx_valid), .in_ready(b_tx_ready), .in_data(b_tx_data),
                .out_valid(a_rx_valid), .out_ready(a_rx_ready), .out_data(a_rx_data)
            );
        end else begin : passthrough_ready
            flit_pipe #(.WIDTH(WIDTH)) a_to_b (
                .clk(clk), .rst_n(rst_n),
                .in_valid(a_tx_valid), .in_ready(a_tx_ready), .in_data(a_tx_data),
                .out_valid(b_rx_valid), .out_ready(b_rx_ready), .out_data(b_rx_data)
            );
            flit_pipe #(.WIDTH(WIDTH)) b_to_a (
                .clk(clk), .rst_n(rst_n),
                .in_valid(b_tx_valid), .in_ready(b_tx_ready), .in_data(b_tx_data),
                .out_valid(a_rx_valid), .out_ready(a_rx_ready), .out_data(a_rx_data)
            );
        end
    endgenerate
endmodule

`default_nettype wire
