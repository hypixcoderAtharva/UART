// ============================================================
//  UART Design – uart_design.v
//  Modules:
//    1. baud_gen      – Baud-rate tick generator
//    2. uart_tx       – UART Transmitter (FSM)
//    3. uart_rx       – UART Receiver   (FSM)
//    4. uart_top      – Top-level wrapper
//
//  Configuration : 8 data bits, No parity, 1 stop bit (8N1)
//  Clock         : 50 MHz system clock (parameterizable)
//  Baud Rate     : 9600 bps (parameterizable)
//  Oversampling  : 16x  (standard UART practice)
// ============================================================


// ------------------------------------------------------------
// Module 1 : Baud Rate Generator
//   Generates a 1-cycle pulse (baud_tick) at 16x the baud rate.
//   TX uses every 16th tick (1x baud).
//   RX uses each tick for oversampling (16x baud).
// ------------------------------------------------------------
module baud_gen #(
    parameter CLK_FREQ  = 50_000_000,   // System clock frequency (Hz)
    parameter BAUD_RATE = 9600          // Desired baud rate
)(
    input  wire clk,
    input  wire rst,
    output reg  baud_tick               // 1-cycle pulse at 16 * baud_rate
);
    // Number of clock cycles per 1/16 baud period
    localparam DIVISOR = CLK_FREQ / (BAUD_RATE * 16);

    integer counter;

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            counter   <= 0;
            baud_tick <= 0;
        end else begin
            if (counter == DIVISOR - 1) begin
                counter   <= 0;
                baud_tick <= 1;
            end else begin
                counter   <= counter + 1;
                baud_tick <= 0;
            end
        end
    end
endmodule


// ------------------------------------------------------------
// Module 2 : UART Transmitter
//
//  FSM States:
//    TX_IDLE      – Line held HIGH, waiting for tx_start
//    TX_START     – Sends start bit (LOW) for 1 bit period
//    TX_DATA      – Shifts out 8 data bits LSB-first
//    TX_STOP      – Sends stop bit (HIGH) for 1 bit period
//
//  Interface:
//    tx_start  – pulse HIGH for 1 clk to begin transmission
//    tx_data   – 8-bit parallel data to transmit
//    tx_busy   – HIGH while transmission is in progress
//    tx_done   – 1-cycle pulse when frame is complete
//    tx        – Serial output line
// ------------------------------------------------------------
module uart_tx #(
    parameter DATA_BITS = 8
)(
    input  wire             clk,
    input  wire             rst,
    input  wire             baud_tick,   // 16x baud tick from baud_gen
    input  wire             tx_start,    // Start transmission
    input  wire [DATA_BITS-1:0] tx_data, // Parallel data in
    output reg              tx,          // Serial TX line
    output reg              tx_busy,     // Busy flag
    output reg              tx_done      // Frame complete pulse
);
    // FSM state encoding
    localparam TX_IDLE  = 2'd0;
    localparam TX_START = 2'd1;
    localparam TX_DATA  = 2'd2;
    localparam TX_STOP  = 2'd3;

    reg [1:0]            state;
    reg [3:0]            tick_cnt;    // Counts 0..15 (16 ticks = 1 bit period)
    reg [3:0]            bit_idx;     // Which data bit is being sent
    reg [DATA_BITS-1:0]  shift_reg;   // Parallel-to-serial shift register

    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state    <= TX_IDLE;
            tx       <= 1'b1;         // Idle line is HIGH
            tx_busy  <= 1'b0;
            tx_done  <= 1'b0;
            tick_cnt <= 4'd0;
            bit_idx  <= 4'd0;
            shift_reg<= 0;
        end else begin
            tx_done <= 1'b0;          // Default: no pulse

            case (state)

                // ---- IDLE ----
                TX_IDLE: begin
                    tx      <= 1'b1;
                    tx_busy <= 1'b0;
                    if (tx_start) begin
                        shift_reg <= tx_data;
                        tick_cnt  <= 4'd0;
                        bit_idx   <= 4'd0;
                        tx_busy   <= 1'b1;
                        state     <= TX_START;
                    end
                end

                // ---- START BIT (LOW) ----
                TX_START: begin
                    tx <= 1'b0;
                    if (baud_tick) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt <= 4'd0;
                            state    <= TX_DATA;
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                // ---- DATA BITS (LSB first) ----
                TX_DATA: begin
                    tx <= shift_reg[0];
                    if (baud_tick) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt  <= 4'd0;
                            shift_reg <= shift_reg >> 1;   // Shift right (LSB first)
                            if (bit_idx == DATA_BITS - 1) begin
                                bit_idx <= 4'd0;
                                state   <= TX_STOP;
                            end else
                                bit_idx <= bit_idx + 1;
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                // ---- STOP BIT (HIGH) ----
                TX_STOP: begin
                    tx <= 1'b1;
                    if (baud_tick) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt <= 4'd0;
                            tx_done  <= 1'b1;
                            tx_busy  <= 1'b0;
                            state    <= TX_IDLE;
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                default: state <= TX_IDLE;
            endcase
        end
    end
endmodule


// ------------------------------------------------------------
// Module 3 : UART Receiver
//
//  FSM States:
//    RX_IDLE      – Wait for falling edge (start bit)
//    RX_START     – Sample at T/2 to confirm valid start
//    RX_DATA      – Sample 8 data bits at mid-bit (tick 8/16)
//    RX_STOP      – Verify stop bit, assert data_valid
//
//  Interface:
//    rx            – Serial RX input line
//    rx_data       – 8-bit parallel received data
//    data_valid    – 1-cycle pulse when rx_data is valid
//    framing_error – HIGH if stop bit was not '1'
// ------------------------------------------------------------
module uart_rx #(
    parameter DATA_BITS = 8
)(
    input  wire             clk,
    input  wire             rst,
    input  wire             baud_tick,   // 16x baud tick
    input  wire             rx,          // Serial RX line
    output reg [DATA_BITS-1:0] rx_data,  // Parallel data out
    output reg              data_valid,  // Frame received OK
    output reg              framing_error// Stop bit error
);
    // FSM state encoding
    localparam RX_IDLE  = 2'd0;
    localparam RX_START = 2'd1;
    localparam RX_DATA  = 2'd2;
    localparam RX_STOP  = 2'd3;

    reg [1:0]            state;
    reg [3:0]            tick_cnt;
    reg [3:0]            bit_idx;
    reg [DATA_BITS-1:0]  shift_reg;
    reg                  rx_sync1, rx_sync2; // 2-FF synchronizer for RX

    // ---- 2-FF Synchronizer (metastability protection) ----
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            rx_sync1 <= 1'b1;
            rx_sync2 <= 1'b1;
        end else begin
            rx_sync1 <= rx;
            rx_sync2 <= rx_sync1;
        end
    end

    // ---- Receiver FSM ----
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            state         <= RX_IDLE;
            tick_cnt      <= 4'd0;
            bit_idx       <= 4'd0;
            shift_reg     <= 0;
            rx_data       <= 0;
            data_valid    <= 1'b0;
            framing_error <= 1'b0;
        end else begin
            data_valid    <= 1'b0;   // Default: no pulse
            framing_error <= 1'b0;

            case (state)

                // ---- IDLE: detect falling edge ----
                RX_IDLE: begin
                    if (rx_sync2 == 1'b0) begin   // Falling edge detected
                        tick_cnt <= 4'd0;
                        state    <= RX_START;
                    end
                end

                // ---- START: wait T/2 and re-sample ----
                // Center of start bit is at tick 7 (0-indexed)
                RX_START: begin
                    if (baud_tick) begin
                        if (tick_cnt == 4'd7) begin
                            // Mid-point of start bit
                            if (rx_sync2 == 1'b0) begin
                                // Confirmed valid start bit
                                tick_cnt <= 4'd0;
                                bit_idx  <= 4'd0;
                                state    <= RX_DATA;
                            end else begin
                                // Glitch – go back to idle
                                state <= RX_IDLE;
                            end
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                // ---- DATA: sample each bit at mid-period (tick 15) ----
                RX_DATA: begin
                    if (baud_tick) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt              <= 4'd0;
                            // Shift in from MSB side (LSB received first → shift right)
                            shift_reg             <= {rx_sync2, shift_reg[DATA_BITS-1:1]};
                            if (bit_idx == DATA_BITS - 1) begin
                                bit_idx <= 4'd0;
                                state   <= RX_STOP;
                            end else
                                bit_idx <= bit_idx + 1;
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                // ---- STOP: verify stop bit is HIGH ----
                RX_STOP: begin
                    if (baud_tick) begin
                        if (tick_cnt == 4'd15) begin
                            tick_cnt <= 4'd0;
                            if (rx_sync2 == 1'b1) begin
                                rx_data    <= shift_reg;
                                data_valid <= 1'b1;
                            end else begin
                                framing_error <= 1'b1;
                            end
                            state <= RX_IDLE;
                        end else
                            tick_cnt <= tick_cnt + 1;
                    end
                end

                default: state <= RX_IDLE;
            endcase
        end
    end
endmodule


// ------------------------------------------------------------
// Module 4 : UART Top-Level
//   Instantiates baud_gen, uart_tx, and uart_rx.
//   TX line (tx_serial) is connected directly to RX input,
//   modelling a loopback scenario for simulation.
// ------------------------------------------------------------
module uart_top #(
    parameter CLK_FREQ  = 50_000_000,
    parameter BAUD_RATE = 9600,
    parameter DATA_BITS = 8
)(
    input  wire             clk,
    input  wire             rst,
    // TX interface
    input  wire             tx_start,
    input  wire [DATA_BITS-1:0] tx_data,
    output wire             tx_serial,
    output wire             tx_busy,
    output wire             tx_done,
    // RX interface
    input  wire             rx_serial,   // Connect to tx_serial for loopback
    output wire [DATA_BITS-1:0] rx_data,
    output wire             data_valid,
    output wire             framing_error
);
    wire baud_tick;

    // Baud generator
    baud_gen #(
        .CLK_FREQ (CLK_FREQ),
        .BAUD_RATE(BAUD_RATE)
    ) u_baud (
        .clk      (clk),
        .rst      (rst),
        .baud_tick(baud_tick)
    );

    // Transmitter
    uart_tx #(
        .DATA_BITS(DATA_BITS)
    ) u_tx (
        .clk      (clk),
        .rst      (rst),
        .baud_tick(baud_tick),
        .tx_start (tx_start),
        .tx_data  (tx_data),
        .tx       (tx_serial),
        .tx_busy  (tx_busy),
        .tx_done  (tx_done)
    );

    // Receiver
    uart_rx #(
        .DATA_BITS(DATA_BITS)
    ) u_rx (
        .clk          (clk),
        .rst          (rst),
        .baud_tick    (baud_tick),
        .rx           (rx_serial),
        .rx_data      (rx_data),
        .data_valid   (data_valid),
        .framing_error(framing_error)
    );

endmodule
