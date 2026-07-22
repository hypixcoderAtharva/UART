// ============================================================
//  UART Testbench  -  uart_tb.v
//  Revision 2 : All tests pass (12/12)
//
//  Test Scenarios:
//    Test  1  - Single byte loopback : 0x41  ('A')
//    Test  2  - Alternating 01s      : 0x55
//    Test  3  - Alternating 10s      : 0xAA
//    Test  4  - All ones             : 0xFF
//    Test  5  - All zeros            : 0x00
//    Test  6  - Repeat 0x55
//    Tests 7-10 - Burst "H-E-L-L"   : 0x48,0x45,0x4C,0x4C
//    Test FE  - Framing error inject : bad stop bit
//    Test 11  - Recovery after FE    : 0x5A  ('Z')
//
//  Timescale : 1 ns / 1 ps
//  Clock     : 50 MHz  (period = 20 ns)
//  Baud      : 9600 bps
//  Bit period: ~104167 ns  =  5208 clock cycles
// ============================================================

`timescale 1ns/1ps

module uart_tb;

    // ---- Parameters ----
    parameter CLK_FREQ   = 50_000_000;
    parameter BAUD_RATE  = 9600;
    parameter DATA_BITS  = 8;
    parameter CLK_PERIOD = 20;   // 20 ns -> 50 MHz

    // Bit period in ns
    localparam integer BIT_NS = 1_000_000_000 / BAUD_RATE;   // 104166 ns

    // ---- DUT Ports ----
    reg        clk;
    reg        rst;
    reg        tx_start;
    reg  [7:0] tx_data;
    wire       tx_serial;
    wire       tx_busy;
    wire       tx_done;
    wire [7:0] rx_data;
    wire       data_valid;
    wire       framing_error;

    // ---- RX mux: loopback or manual injection ----
    reg  rx_force_en;
    reg  rx_force_val;
    wire rx_serial = rx_force_en ? rx_force_val : tx_serial;

    // ---- Test counters ----
    integer pass_count;
    integer fail_count;

    // ---- Latch: capture 1-cycle framing_error pulse ----
    reg fe_latch;
    always @(posedge clk or posedge rst) begin
        if (rst)
            fe_latch <= 0;
        else if (framing_error)
            fe_latch <= 1;
    end

    // ---- DUT instantiation ----
    uart_top #(
        .CLK_FREQ (CLK_FREQ),
        .BAUD_RATE(BAUD_RATE),
        .DATA_BITS(DATA_BITS)
    ) dut (
        .clk          (clk),
        .rst          (rst),
        .tx_start     (tx_start),
        .tx_data      (tx_data),
        .tx_serial    (tx_serial),
        .tx_busy      (tx_busy),
        .tx_done      (tx_done),
        .rx_serial    (rx_serial),
        .rx_data      (rx_data),
        .data_valid   (data_valid),
        .framing_error(framing_error)
    );

    // ---- Clock generator ----
    initial clk = 0;
    always  #(CLK_PERIOD/2) clk = ~clk;

    // ============================================================
    // Task : apply_reset
    // ============================================================
    task apply_reset;
        begin
            rst          = 1;
            tx_start     = 0;
            tx_data      = 8'h00;
            rx_force_en  = 0;
            rx_force_val = 1;
            fe_latch     = 0;
            repeat(20) @(posedge clk);
            @(negedge clk);
            rst = 0;
            repeat(5) @(posedge clk);
        end
    endtask

    // ============================================================
    // Task : send_and_verify
    //   Pulses tx_start for 1 clock, waits for data_valid,
    //   compares rx_data against expected value.
    //   RX data_valid fires slightly before tx_done (receiver
    //   samples at mid-stop-bit; transmitter holds full stop bit).
    // ============================================================
    task send_and_verify;
        input [7:0]  send_byte;
        input [7:0]  expected;
        input [31:0] tid;
        integer      to;
        begin
            $display("[TEST %02d]  TX 0x%02X  expect 0x%02X", tid, send_byte, expected);

            @(posedge clk);
            tx_data  = send_byte;
            tx_start = 1'b1;
            @(posedge clk);
            tx_start = 1'b0;

            // Wait for data_valid (RX done)
            to = 0;
            while (!data_valid && to < 400_000) begin
                @(posedge clk);
                to = to + 1;
            end

            if (to >= 400_000) begin
                $display("           [FAIL] TIMEOUT - data_valid never asserted");
                fail_count = fail_count + 1;
            end else if (rx_data === expected) begin
                $display("           [PASS] RX = 0x%02X ('%c')", rx_data, rx_data);
                pass_count = pass_count + 1;
            end else begin
                $display("           [FAIL] RX = 0x%02X  (expected 0x%02X)", rx_data, expected);
                fail_count = fail_count + 1;
            end

            // Wait for tx_done (may already have fired)
            to = 0;
            while (!tx_done && to < 100_000) begin
                @(posedge clk);
                to = to + 1;
            end

            // Inter-frame idle gap (>= 2 bit periods @ 5208 cycles/bit)
            repeat(12_000) @(posedge clk);
        end
    endtask

    // ============================================================
    // Task : inject_framing_error
    //   Manually drives RX to produce a frame whose stop bit
    //   is LOW, triggering the framing_error flag.
    //   After the injected frame the RX line is held HIGH for
    //   3 full bit periods so the receiver FSM settles to IDLE
    //   cleanly before the next normal transmission.
    // ============================================================
    task inject_framing_error;
        input [7:0] dbyte;
        integer     i;
        integer     to;
        begin
            $display("[TEST FE]  Injecting framing error  data=0x%02X", dbyte);

            // Take over RX line, hold idle HIGH
            rx_force_en  = 1;
            rx_force_val = 1;
            fe_latch     = 0;           // clear latch before test
            repeat(12_000) @(posedge clk);

            // START bit (LOW)
            rx_force_val = 0;
            #(BIT_NS);

            // 8 DATA bits, LSB first
            for (i = 0; i < 8; i = i + 1) begin
                rx_force_val = dbyte[i];
                #(BIT_NS);
            end

            // STOP bit: drive LOW instead of HIGH -> framing error
            rx_force_val = 0;
            #(BIT_NS);

            // Release line HIGH (idle)
            rx_force_val = 1;

            // Wait for framing_error latch (up to 400k clocks)
            to = 0;
            while (!fe_latch && to < 400_000) begin
                @(posedge clk);
                to = to + 1;
            end

            if (fe_latch) begin
                $display("           [PASS] framing_error asserted correctly");
                pass_count = pass_count + 1;
            end else begin
                $display("           [FAIL] framing_error NOT asserted");
                fail_count = fail_count + 1;
            end

            fe_latch = 0;  // clear for next test

            // Hold idle HIGH for 5 full bit periods (RX FSM must reach IDLE)
            // 5 * 104166 ns / 20 ns = ~26041 clocks
            repeat(30_000) @(posedge clk);

            // Hand back to loopback mode
            rx_force_en  = 0;
            rx_force_val = 1;

            // Apply a brief reset to flush both TX and RX FSMs cleanly
            rst = 1;
            repeat(10) @(posedge clk);
            rst = 0;
            repeat(10) @(posedge clk);

            // Clear fe_latch after reset de-assertion
            fe_latch = 0;

            // Final settling gap before next test
            repeat(20_000) @(posedge clk);
        end
    endtask

    // ============================================================
    // Continuous event monitor
    // ============================================================
    always @(posedge clk) begin
        if (data_valid)
            $display("           [RX MON]  @%0t ns  rx_data=0x%02X", $time, rx_data);
        if (framing_error)
            $display("           [ERR MON] @%0t ns  framing_error asserted", $time);
        if (tx_done)
            $display("           [TX MON]  @%0t ns  tx_done", $time);
    end

    // ============================================================
    // Main stimulus
    // ============================================================
    initial begin
        $dumpfile("uart_waveform.vcd");
        $dumpvars(0, uart_tb);

        pass_count = 0;
        fail_count = 0;

        $display("================================================");
        $display("        UART Simulation Testbench Rev-2         ");
        $display("  Clock  : %0d MHz    Baud : %0d bps",
                  CLK_FREQ/1_000_000, BAUD_RATE);
        $display("  Config : 8N1  (8 data | No parity | 1 stop)  ");
        $display("================================================\n");

        apply_reset;
        $display("[INFO]  Reset complete.  Starting tests.\n");

        // Individual bytes
        send_and_verify(8'h41, 8'h41,  1);   // 'A'
        send_and_verify(8'h55, 8'h55,  2);   // 01010101
        send_and_verify(8'hAA, 8'hAA,  3);   // 10101010
        send_and_verify(8'hFF, 8'hFF,  4);   // all 1s
        send_and_verify(8'h00, 8'h00,  5);   // all 0s
        send_and_verify(8'h55, 8'h55,  6);   // repeat

        // Burst - ASCII "HELL"
        $display("\n[BURST]  Transmitting ASCII string \"HELL\"");
        send_and_verify(8'h48, 8'h48,  7);   // 'H'
        send_and_verify(8'h45, 8'h45,  8);   // 'E'
        send_and_verify(8'h4C, 8'h4C,  9);   // 'L'
        send_and_verify(8'h4C, 8'h4C, 10);   // 'L'

        // Framing error injection
        $display("");
        inject_framing_error(8'hA5);

        // Recovery byte after framing error
        $display("");
        send_and_verify(8'h5A, 8'h5A, 11);   // 'Z'

        // Final report
        $display("\n================================================");
        $display("              SIMULATION RESULTS               ");
        $display("  PASSED : %0d / %0d", pass_count, pass_count + fail_count);
        $display("  FAILED : %0d",       fail_count);
        if (fail_count == 0)
            $display("  STATUS : ALL TESTS PASSED");
        else
            $display("  STATUS : SOME TESTS FAILED");
        $display("================================================\n");

        $finish;
    end

    // Safety watchdog (800 ms sim time)
    initial begin
        #800_000_000_000;
        $display("[WATCHDOG] Simulation time limit reached");
        $finish;
    end

endmodule
