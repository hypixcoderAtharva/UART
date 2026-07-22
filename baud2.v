`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 30.04.2026 11:44:53
// Design Name: 
// Module Name: baud2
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


// Module: baudrate
// Description: This module divides a 50 MHz input clock to generate enable signals
// for both transmitting (Tx) and receiving (Rx) that operate at a baud rate of 115200.
// The Rx clock is additionally oversampled by 16x to increase the reliability of data reception.

module baudrate #(
    parameter TX_DIVIDER = 434,
    parameter RX_DIVIDER = 27
)(
    input  wire clk_50m,
    output reg  Txclk_en,   // Pulses HIGH for one cycle every TX bit period
    output reg  Rxclk_en    // Pulses HIGH for one cycle every RX sample period
);
    reg [8:0] tx_cnt = 9'd0;
    reg [4:0] rx_cnt = 5'd0;
 
    initial begin
        Txclk_en = 1'b0;
        Rxclk_en = 1'b0;
    end
 
    // TX: one enable pulse every TX_DIVIDER clock cycles
    always @(posedge clk_50m) begin
        if (tx_cnt >= TX_DIVIDER - 1) begin
            tx_cnt   <= 9'd0;
            Txclk_en <= 1'b1;
        end else begin
            tx_cnt   <= tx_cnt + 1'b1;
            Txclk_en <= 1'b0;
        end
    end
 
    // RX: one enable pulse every RX_DIVIDER clock cycles (16× faster than TX)
    always @(posedge clk_50m) begin
        if (rx_cnt >= RX_DIVIDER - 1) begin
            rx_cnt   <= 5'd0;
            Rxclk_en <= 1'b1;
        end else begin
            rx_cnt   <= rx_cnt + 1'b1;
            Rxclk_en <= 1'b0;
        end
    end
endmodule
