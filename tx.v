`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 30.04.2026 11:23:22
// Design Name: 
// Module Name: tx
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


// Module: transmitter
// Description: This module simulates the behavior of a UART transmitter.
// It takes an 8-bit data input and transmits it serially based on clock and enable signals.
// The transmission process involves four states: IDLE, START, DATA, and STOP.

module transmitter (
    input  wire       clk_50m,
    input  wire       clken,        // Baud-rate enable (from baudrate module)
    input  wire       Tx_en,        // Active-HIGH: start transmission
    input  wire [7:0] data_in,      // Byte to transmit
    output reg        Tx,           // Serial output line
    output wire       Tx_busy       // HIGH while transmitting
);
    // [GEN] localparam prevents accidental external override of state encoding
    localparam TX_IDLE  = 2'b00;
    localparam TX_START = 2'b01;
    localparam TX_DATA  = 2'b10;
    localparam TX_STOP  = 2'b11;
 
    reg [1:0] state   = TX_IDLE;
    reg [7:0] data    = 8'h00;  // Internal latch — isolates data_in mid-frame
    reg [2:0] bit_pos = 3'h0;
 
    initial Tx = 1'b1;  // UART idle line is logic HIGH
 
    always @(posedge clk_50m) begin
        case (state)
 
            TX_IDLE: begin
                Tx <= 1'b1;                 // Keep line idle
                // [TX-1] clken added: latch data aligned to baud boundary
                // [TX-2] Tx_en active-HIGH: natural, readable logic
                if (clken && Tx_en) begin
                    state   <= TX_START;
                    data    <= data_in;     // Latch data_in now; safe to change externally after this
                    bit_pos <= 3'h0;
                end
            end
 
            TX_START: begin
                if (clken) begin
                    Tx    <= 1'b0;          // Start bit is always logic LOW
                    state <= TX_DATA;
                end
            end
 
            TX_DATA: begin
                if (clken) begin
                    Tx      <= data[bit_pos];   // LSB first
                    bit_pos <= bit_pos + 1'b1;
                    if (bit_pos == 3'h7)        // All 8 bits sent
                        state <= TX_STOP;
                end
            end
 
            TX_STOP: begin
                if (clken) begin
                    Tx    <= 1'b1;          // Stop bit is always logic HIGH
                    state <= TX_IDLE;
                end
            end
 
            default: begin
                Tx    <= 1'b1;
                state <= TX_IDLE;
            end
        endcase
    end
 
    // Combinational busy flag — HIGH in any state other than idle
    assign Tx_busy = (state != TX_IDLE);
 
endmodule