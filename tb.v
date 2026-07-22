`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 30.04.2026 11:25:01
// Design Name: 
// Module Name: tb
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


// Testbench Module: uart_TB
// Description: This testbench is designed to verify the functionality of a UART module 
// by implementing a serial loopback. It transmits data bytes and checks if the received 
// data matches the transmitted data. This ensures both the transmitter and receiver 
// components of the UART are functioning correctly.

//`include "uart.v" // Include the UART module definition

module uart_TB ();
 
    // ------------------------------------------------------------------
    // Simulation parameters
    // ------------------------------------------------------------------
    // Small dividers make the simulation run fast.
    // TX=16 means each bit lasts 16 clock cycles.
    // RX=1  means the RX oversampler ticks every clock cycle,
    //       giving 16 samples per bit (16 × 1 = 16 = TX).
    localparam TX_DIV     = 16;
    localparam RX_DIV     = 1;
    localparam TEST_BYTES = 8;          // How many bytes to verify
    localparam TIMEOUT    = 500_000;    // Simulation cycle limit
 
    // ------------------------------------------------------------------
    // Signal declarations
    // ------------------------------------------------------------------
    reg  [7:0] data      = 8'hA0;  // First byte to send; increments each round
    reg        clk       = 1'b0;
    reg        Tx_en     = 1'b0;
    reg        Rx_en     = 1'b1;   // Always enabled for loopback
    reg        ready_clr = 1'b0;
 
    wire       Tx_busy;
    wire       ready;
    wire       frame_err;
    wire [7:0] Rx_data;
    wire       loopback;            // TX output wired directly to RX input
    wire [7:0] LEDR;                // [TB-1] connected (was missing)
    wire       Tx2;                 // [TB-1] connected (was missing)
 
    // ------------------------------------------------------------------
    // DUT instantiation
    // [TB-2] Override dividers for fast simulation
    // ------------------------------------------------------------------
    uart #(
        .TX_DIVIDER(TX_DIV),
        .RX_DIVIDER(RX_DIV)
    ) dut (
        .clk_50m  (clk),
        .data_in  (data),
        .Tx_en    (Tx_en),
        .Tx       (loopback),   // Loopback: TX ? RX
        .Tx_busy  (Tx_busy),
        .Rx       (loopback),
        .Rx_en    (Rx_en),
        .ready_clr(ready_clr),
        .ready    (ready),
        .frame_err(frame_err),
        .data_out (Rx_data),
        .LEDR     (LEDR),       // [TB-1] was unconnected
        .Tx2      (Tx2)         // [TB-1] was unconnected
    );
 
    // ------------------------------------------------------------------
    // Clock: 2 ns period ? 500 MHz (fast for simulation)
    // ------------------------------------------------------------------
    always #1 clk = ~clk;
 
    // ------------------------------------------------------------------
    // [TB-5] Timeout watchdog: simulation cannot hang forever
    // ------------------------------------------------------------------
    initial begin
        #(TIMEOUT * 2);
        $display("[TIMEOUT] Simulation exceeded %0d cycles — aborting.", TIMEOUT);
        $finish;
    end
 
    // ------------------------------------------------------------------
    // [TB-6] Frame error monitor: print when framing error detected
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (frame_err)
            $display("[FRAME ERROR] Framing error detected at time %0t ns", $time);
    end
 
    // ------------------------------------------------------------------
    // Main test sequence
    // [TB-3] Deterministic loop — guaranteed to finish
    // [TB-4] Tx_en pulsed correctly
    // ------------------------------------------------------------------
    integer i;
    reg [7:0] expected;
    integer   pass_cnt;
    integer   fail_cnt;
 
    initial begin
        $dumpfile("uart.vcd");
        $dumpvars(0, uart_TB);
 
        pass_cnt = 0;
        fail_cnt = 0;
 
        $display("============================================");
        $display(" UART Loopback Test: %0d bytes from 0x%02X", TEST_BYTES, data);
        $display("============================================");
 
        for (i = 0; i < TEST_BYTES; i = i + 1) begin
 
            expected = data;  // Remember what we're sending
 
            // ---- Trigger exactly one byte --------------------------------
            // 1. Assert Tx_en
            @(posedge clk);
            Tx_en = 1'b1;
 
            // 2. Wait until the transmitter actually starts
            //    (it checks clken, so may take a few cycles)
            @(posedge Tx_busy);
 
            // 3. Deassert Tx_en so it sends only this one byte
            @(posedge clk);
            Tx_en = 1'b0;
 
            // ---- Wait for the receiver to signal data ready --------------
            @(posedge ready);
            #2;  // Let signals settle
 
            // ---- Compare -------------------------------------------------
            if (Rx_data === expected) begin
                $display("  PASS [%0d]: 0x%02X verified", i, expected);
                pass_cnt = pass_cnt + 1;
            end else begin
                $display("  FAIL [%0d]: sent 0x%02X, received 0x%02X", i, expected, Rx_data);
                fail_cnt = fail_cnt + 1;
            end
 
            // ---- Clear ready flag and prepare next byte ------------------
            ready_clr = 1'b1;
            #2;
            ready_clr = 1'b0;
            #4;
 
            data = data + 8'h01;  // Increment byte value
        end
 
        // ---- Summary -----------------------------------------------------
        $display("============================================");
        $display(" Results: %0d / %0d PASSED,  %0d FAILED", pass_cnt, TEST_BYTES, fail_cnt);
        if (fail_cnt == 0)
            $display(" ALL TESTS PASSED");
        else
            $display(" SOME TESTS FAILED");
        $display("============================================");
 
        $finish;  // [TB-3] Definite end — simulation never runs forever
    end
 
endmodule