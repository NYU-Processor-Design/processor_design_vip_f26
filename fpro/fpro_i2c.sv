// ============================================================================
// fpro_i2c.sv : I2C master core (slot 4)                         [ASSIGNMENT]
//
// WHAT IT DOES
//   I2C is a two-wire bus (SCL clock, SDA data) shared by many devices
//   (sensors, EEPROMs, ...), each with a 7-bit address. Both wires are OPEN
//   DRAIN: a device can only pull a line low or let go of it; a pull-up
//   resistor makes it 1 when nobody pulls. So this core never drives a 1:
//     *_o = 0  pull the line low          *_o = 1  release it
//     *_i      the actual level of the line (what everybody sees)
//   The board's top level turns *_o into real open-drain pins (arty_top.sv).
//   On the board: shield header SCL / SDA, with the on-board pull-ups on.
//
//   Software drives the bus one COMMAND at a time:
//     START    SDA falls while SCL is high (bus is now ours; SCL is then held low)
//     WR       send 8 bits MSB first, then read the 9th (ACK) bit from the slave
//     RD       read 8 bits, then send the ACK bit (0 = "more please",
//              1 = NACK = "that was the last byte")
//     STOP     SDA rises while SCL is high (bus released)
//     RESTART  a START without a STOP first (switch from writing to reading)
//   Example, read register 3 of the device at 0x50:
//     START, WR 0xA0 (=0x50<<1|W), WR 0x03, RESTART, WR 0xA1 (=0x50<<1|R), RD last, STOP
//
// TIMING: everything is built from quarter periods of (dvsr+1) clocks;
//   f_scl = f_clk / (4 * (dvsr + 1)).   One data/ACK bit = 4 quarters:
//        q1          q2          q3          q4
//   SCL  low         high        high        low
//   SDA  <- set the bit while SCL is low; hold it while SCL is high ->
//                    sample SDA at the END of q2 (middle of the high time)
//   SDA may only change while SCL is low, EXCEPT for START (falls) and STOP
//   (rises), which happen while SCL is high: that is how devices tell them
//   apart from data.
//     START   (from idle: SCL=1, SDA=1)  SDA=0 for 2 quarters, then SCL=0 -> hold
//     STOP    (from hold: SCL=0)         SDA=0 1q; SCL=1 2q; SDA=1 2q -> idle
//     RESTART (from hold)                SDA=1 1q; SCL=1 2q; then a START
//
// FILE CONTENTS: two modules (finish both)
//   fpro_i2c_master   executes one command at a time
//   fpro_i2c          slot wrapper: registers + the master
//
// REGISTER MAP (word offsets inside the slot)
//   offset | access | contents
//   -------+--------+---------------------------------------------------------
//     0    |  R     | [7:0] byte from the last RD command
//          |        | [8]   ACK: 1 if the slave acknowledged the last WR byte
//          |        | [9]   READY: 1 = a new command may be written
//     1    |  W/R   | [15:0] dvsr. Reset value 62 (~100 kHz at 25 MHz)
//     2    |  W     | command: [10:8] = 0 START, 1 WR, 2 RD, 3 STOP, 4 RESTART
//          |        |          [7:0]  = byte to send (WR);  [0] = 1 "last byte" (RD)
//   other  |  R     | 0
//
// REQUIREMENTS
//   R1  START is accepted only when idle; WR, RD, STOP, RESTART only after a
//       START (bus held, SCL low). Any other command is ignored.
//   R2  READY is 1 when idle or holding the bus between commands, 0 while a
//       command runs. A command written while READY = 0 is ignored.
//   R3  Bit timing and the START/STOP/RESTART sequences exactly as above.
//       After reset and after STOP both lines are released (1).
//   R4  WR: the 9th bit is read with SDA released; ACK = (SDA was 0).
//       RD: SDA released for 8 bits; the 9th bit drives 0 (ACK) or, if
//       data[0] of the command was 1, releases SDA (NACK).
//   R5  scl_o / sda_o must come from flip-flops (no glitches on the bus).
//   R6  Registers change only when cs && write && (addr == offset); rd_data is
//       combinational; always_ff / always_comb / logic; synchronous reset.
//   (Clock stretching by slow slaves is NOT required: i2c_scl_i may be unused.)
//
// HINTS
//   * States: IDLE, START1, HOLD, D1..D4 (the four quarters of a bit),
//     STOP1..STOP3, RESTART1, RESTART2 (typedef enum). A counter times the
//     quarters; a flag or a second count handles the 2-quarter states.
//   * One 9-bit shift register can hold what to send: {data, 1} for WR,
//     {8'hFF, last} for RD; another collects what was sampled.
//   * Registering the outputs one clock behind the state is fine.
//   * Chu's "FPGA Prototyping by SystemVerilog Examples" has an I2C chapter
//     with a similar command-based design.
//
// TEST IT
//   sw/run_unit_test.sh i2c       this file alone, vs. an I2C memory model (tb/unit/tb_i2c.sv)
//   sw/run_soc_test.sh i2c        + driver + fpro_mmio_sys (sw/tests/i2c_test.cpp)
// ======================== END OF SPECIFICATION ========================

// ---------------------------------------------------------------------------
// Bus engine: executes one command at a time
// ---------------------------------------------------------------------------
module fpro_i2c_master (
    input  logic        clk,
    input  logic        reset,
    input  logic [15:0] dvsr,              // quarter period = dvsr+1 clocks
    input  logic        wr_cmd,            // 1-clock pulse: a new command
    input  logic [2:0]  cmd,               // 0 START, 1 WR, 2 RD, 3 STOP, 4 RESTART
    input  logic [7:0]  din,               // WR: byte to send; RD: din[0] = last byte
    output logic [7:0]  dout,              // byte from the last RD
    output logic        ack,               // 1 = last WR byte was acknowledged
    output logic        ready,             // 1 = idle or holding the bus
    output logic        scl_o,             // 0 = pull SCL low, 1 = release
    output logic        sda_o,             // 0 = pull SDA low, 1 = release
    input  logic        scl_i,             // actual SCL level (only for clock stretching)
    input  logic        sda_i              // actual SDA level
);
    // command codes
    localparam logic [2:0] CMD_START = 3'd0, CMD_WR = 3'd1, CMD_RD = 3'd2,
                           CMD_STOP  = 3'd3, CMD_RESTART = 3'd4;

    typedef enum logic [3:0] {
        IDLE,
        START1,
        HOLD,
        D1,
        D2,
        D3,
        D4,
        STOP1,
        STOP2,
        STOP3,
        RESTART1,
        RESTART2
    } state_t;

    state_t state;

    logic [15:0] qcnt;
    logic        two_q;
    logic [3:0]  bit_cnt;
    logic [8:0]  tx_shift;
    logic [7:0]  rx_shift;
    logic        read_op;

    // A new command can only be accepted while idle or
    // while holding the bus between commands.
    always_comb begin
        ready = (state == IDLE) || (state == HOLD);
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state    <= IDLE;
            qcnt     <= 16'd0;
            two_q    <= 1'b0;
            bit_cnt  <= 4'd0;
            tx_shift <= 9'h1FF;
            rx_shift <= 8'd0;
            read_op  <= 1'b0;

            dout  <= 8'd0;
            ack   <= 1'b0;

            // Open-drain: 1 means release the line.
            scl_o <= 1'b1;
            sda_o <= 1'b1;

        end else begin

            case (state)

                // IDLE
                IDLE: begin
                    qcnt <= 16'd0;

                    // START is the only valid command from IDLE.
                    if (wr_cmd && (cmd == CMD_START)) begin
                        // START condition:
                        // SDA falls while SCL remains high.
                        scl_o <= 1'b1;
                        sda_o <= 1'b0;

                        qcnt  <= 16'd0;
                        two_q <= 1'b0;
                        state <= START1;
                    end
                end


                // START
                // Hold SDA low while SCL high for two quarters.
                // Then pull SCL low and enter HOLD.
                START1: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (!two_q) begin
                            two_q <= 1'b1;
                        end else begin
                            two_q <= 1'b0;
                            scl_o <= 1'b0;
                            state <= HOLD;
                        end
                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end


                // HOLD
                // We own the bus and hold SCL low.
                HOLD: begin
                    qcnt <= 16'd0;

                    if (wr_cmd) begin
                        case (cmd)

                            // WRITE one byte
                            CMD_WR: begin
                                read_op <= 1'b0;
                                bit_cnt <= 4'd0;

                                // 8 data bits + released ACK bit.
                                tx_shift <= {din, 1'b1};

                                scl_o <= 1'b0;

                                // First bit is MSB.
                                sda_o <= din[7];

                                qcnt  <= 16'd0;
                                state <= D1;
                            end

                            // READ one byte
                            CMD_RD: begin
                                read_op <= 1'b1;
                                bit_cnt <= 4'd0;
                                rx_shift <= 8'd0;

                                // Release SDA for the first 8 bits.
                                // Final bit is master's ACK/NACK:
                                // din[0] = 0 -> ACK
                                // din[0] = 1 -> NACK
                                tx_shift <= {8'hFF, din[0]};

                                scl_o <= 1'b0;
                                sda_o <= 1'b1;

                                qcnt  <= 16'd0;
                                state <= D1;
                            end

                            // STOP
                            CMD_STOP: begin
                                scl_o <= 1'b0;
                                sda_o <= 1'b0;

                                qcnt  <= 16'd0;
                                state <= STOP1;
                            end

                            // REPEATED START
                            CMD_RESTART: begin
                                // First release SDA while SCL is low.
                                scl_o <= 1'b0;
                                sda_o <= 1'b1;

                                qcnt  <= 16'd0;
                                state <= RESTART1;
                            end

                            default: begin
                                // START is invalid while already holding bus.
                            end

                        endcase
                    end
                end

                // D1: SCL LOW
                // SDA was already prepared before entering this state.
                D1: begin
                    if (qcnt == dvsr) begin
                        qcnt  <= 16'd0;
                        scl_o <= 1'b1;
                        state <= D2;
                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                // D2: first HIGH quarter.
                // Sample SDA at the end.
                D2: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (read_op) begin

                            // First 8 bits are slave data.
                            if (bit_cnt < 4'd8) begin
                                rx_shift <= {
                                    rx_shift[6:0],
                                    sda_i
                                };
                            end

                        end else begin

                            // Ninth bit of WR is slave ACK.
                            if (bit_cnt == 4'd8) begin
                                ack <= ~sda_i;
                            end

                        end

                        state <= D3;

                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

  
                // D3: second HIGH quarter.
                D3: begin
                    if (qcnt == dvsr) begin
                        qcnt  <= 16'd0;
                        scl_o <= 1'b0;
                        state <= D4;
                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                // D4: final LOW quarter.
                // Prepare next SDA bit here.
                D4: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (bit_cnt == 4'd8) begin

                            // All 9 bits complete.
                            bit_cnt <= 4'd0;

                            // Release SDA while waiting for next command.
                            sda_o <= 1'b1;

                            if (read_op) begin
                                dout <= rx_shift;
                            end

                            state <= HOLD;

                        end else begin

                            bit_cnt <= bit_cnt + 4'd1;

                            // Move to next outgoing bit.
                            //
                            // Old tx_shift[7] becomes the next
                            // bit before the shift takes effect.
                            sda_o <= tx_shift[7];

                            tx_shift <= {
                                tx_shift[7:0],
                                1'b1
                            };

                            state <= D1;
                        end

                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

   
                // STOP
                // 1q: SCL=0 SDA=0
                // 2q: SCL=1 SDA=0
                // 2q: SCL=1 SDA=1
                STOP1: begin
                    if (qcnt == dvsr) begin
                        qcnt  <= 16'd0;
                        two_q <= 1'b0;

                        scl_o <= 1'b1;
                        sda_o <= 1'b0;

                        state <= STOP2;
                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                STOP2: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (!two_q) begin
                            two_q <= 1'b1;
                        end else begin
                            two_q <= 1'b0;

                            // STOP condition:
                            // SDA rises while SCL is high.
                            sda_o <= 1'b1;

                            state <= STOP3;
                        end

                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                STOP3: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (!two_q) begin
                            two_q <= 1'b1;
                        end else begin
                            two_q <= 1'b0;

                            scl_o <= 1'b1;
                            sda_o <= 1'b1;

                            state <= IDLE;
                        end

                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

  
                // REPEATED START
                // 1q: release SDA while SCL low
                // 2q: SCL high, SDA high
                // then execute START
                RESTART1: begin
                    if (qcnt == dvsr) begin
                        qcnt  <= 16'd0;
                        two_q <= 1'b0;

                        scl_o <= 1'b1;
                        sda_o <= 1'b1;

                        state <= RESTART2;
                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                RESTART2: begin
                    if (qcnt == dvsr) begin
                        qcnt <= 16'd0;

                        if (!two_q) begin
                            two_q <= 1'b1;
                        end else begin
                            two_q <= 1'b0;

                            // Repeated START:
                            // SDA falls while SCL remains high.
                            scl_o <= 1'b1;
                            sda_o <= 1'b0;

                            state <= START1;
                        end

                    end else begin
                        qcnt <= qcnt + 16'd1;
                    end
                end

                default: begin
                    state    <= IDLE;
                    qcnt     <= 16'd0;
                    two_q    <= 1'b0;
                    bit_cnt  <= 4'd0;
                    tx_shift <= 9'h1FF;
                    rx_shift <= 8'd0;
                    read_op  <= 1'b0;

                    dout  <= 8'd0;
                    ack   <= 1'b0;
                    scl_o <= 1'b1;
                    sda_o <= 1'b1;
                end

            endcase
        end
    end    

endmodule

// ---------------------------------------------------------------------------
// Slot wrapper
// ---------------------------------------------------------------------------
module fpro_i2c (
    input  logic        clk,
    input  logic        reset,
    // slot interface (FPro bus)
    input  logic        cs,
    input  logic        read,
    input  logic        write,
    input  logic [4:0]  addr,
    input  logic [31:0] wr_data,
    output logic [31:0] rd_data,
    // external pins (open drain: *_o = 0 pulls the line low, *_i = line level)
    output logic        i2c_scl_o,
    output logic        i2c_sda_o,
    input  logic        i2c_scl_i,
    input  logic        i2c_sda_i
);

    logic [15:0] dvsr;
    logic [7:0]  rx_byte;
    logic        ack;
    logic        ready;
    logic        wr_cmd;

    assign wr_cmd = cs && write && (addr == 5'd2);

    always_ff @(posedge clk) begin
        if (reset)
            dvsr <= 16'd62;
        else if (cs && write && (addr == 5'd1))
            dvsr <= wr_data[15:0];
    end

    fpro_i2c_master master (
        .clk    (clk),
        .reset  (reset),
        .dvsr   (dvsr),

        .wr_cmd (wr_cmd),
        .cmd    (wr_data[10:8]),
        .din    (wr_data[7:0]),

        .dout   (rx_byte),
        .ack    (ack),
        .ready  (ready),

        .scl_o  (i2c_scl_o),
        .sda_o  (i2c_sda_o),
        .scl_i  (i2c_scl_i),
        .sda_i  (i2c_sda_i)
    );

    always_comb begin
        case (addr)
            5'd0:    rd_data = {22'd0, ready, ack, rx_byte};
            5'd1:    rd_data = {16'd0, dvsr};
            default: rd_data = 32'd0;
        endcase
    end
endmodule
