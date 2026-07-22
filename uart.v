`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 30.04.2026 11:22:47
// Design Name: 
// Module Name: uart
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


// Module: uart
// Description: This module integrates the components of a UART interface including
// a baud rate generator, a transmitter, and a receiver. It handles both transmitting
// and receiving data at a specified baud rate, controlled by enabling signals. 

module uart #(
    parameter TX_DIVIDER = 434,  // Override in TB for fast simulation
    parameter RX_DIVIDER = 27
)(
    input  wire       clk_50m,
    // --- Transmit side ---
    input  wire [7:0] data_in,   // Byte to send
    input  wire       Tx_en,     // Active-HIGH: send data_in
    output wire       Tx,        // Serial TX line
    output wire       Tx_busy,   // HIGH while frame is in progress
    // --- Receive side ---
    input  wire       Rx,        // Serial RX line
    input  wire       Rx_en,     // Active-HIGH: enable receiver
    input  wire       ready_clr, // Clears ready after host has read data
    output wire       ready,     // HIGH when a new byte is in data_out
    output wire       frame_err, // HIGH on stop-bit framing error
    output wire [7:0] data_out,  // Received byte
    // --- Debug / board I/O ---
    output wire [7:0] LEDR,      // Mirrors data_in on LEDs
    output wire       Tx2        // Second copy of Tx for dual-port boards
);
    wire Txclk_en, Rxclk_en;
 
    assign LEDR = data_in;
    assign Tx2  = Tx;
 
    baudrate #(
        .TX_DIVIDER(TX_DIVIDER),
        .RX_DIVIDER(RX_DIVIDER)
    ) uart_baud (
        .clk_50m (clk_50m),
        .Txclk_en(Txclk_en),
        .Rxclk_en(Rxclk_en)
    );
 
    transmitter uart_Tx (
        .clk_50m (clk_50m),
        .clken   (Txclk_en),
        .Tx_en   (Tx_en),
        .data_in (data_in),
        .Tx      (Tx),
        .Tx_busy (Tx_busy)
    );
 
    receiver uart_Rx (
        .clk_50m  (clk_50m),
        .clken    (Rxclk_en),
        .Rx       (Rx),
        .Rx_en    (Rx_en),
        .ready_clr(ready_clr),
        .ready    (ready),
        .frame_err(frame_err),
        .data     (data_out)
    );
 
endmodule