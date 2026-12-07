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

    localparam logic [3:0] ACK_BIT = 4'd8;

    typedef enum logic [3:0] {
        ST_IDLE,
        ST_START1,
        ST_HOLD,
        ST_D1,
        ST_D2,
        ST_D3,
        ST_D4,
        ST_STOP1,
        ST_STOP2,
        ST_STOP3,
        ST_RESTART1,
        ST_RESTART2
    } state_e;

    state_e      state_q, state_d;
    logic [15:0] quarter_cnt_q, quarter_cnt_d;
    logic        half_q, half_d;        // second quarter of a 2-quarter state
    logic [3:0]  bit_cnt_q, bit_cnt_d;  // 0..8
    logic [7:0]  tx_shift_q, tx_shift_d;
    logic [7:0]  rx_shift_q, rx_shift_d;
    logic        is_wr_q, is_wr_d;      // 1 = WR command in progress
    logic        rd_last_q, rd_last_d;  // 1 = NACK the byte being read
    logic [7:0]  dout_d;
    logic        ack_d;
    logic        scl_d, sda_d;
    logic        sda_meta_q, sda_sync_q;

    // Clock stretching not required; keep the port so the interface stays fixed.
    logic unused_scl_i;
    assign unused_scl_i = scl_i;

    assign ready = (state_q == ST_IDLE) || (state_q == ST_HOLD);

    always_ff @(posedge clk) begin
        if (reset) begin
            sda_meta_q <= 1'b1;
            sda_sync_q <= 1'b1;
        end else begin
            sda_meta_q <= sda_i;
            sda_sync_q <= sda_meta_q;
        end
    end

    logic tick;
    assign tick = (quarter_cnt_q >= dvsr);

    always_comb begin
        state_d       = state_q;
        quarter_cnt_d = quarter_cnt_q;
        half_d        = half_q;
        bit_cnt_d     = bit_cnt_q;
        tx_shift_d    = tx_shift_q;
        rx_shift_d    = rx_shift_q;
        is_wr_d       = is_wr_q;
        rd_last_d     = rd_last_q;
        dout_d        = dout;
        ack_d         = ack;
        scl_d         = scl_o;
        sda_d         = sda_o;

        if (wr_cmd && ready) begin
            // Accept a new command immediately so READY falls this cycle.
            quarter_cnt_d = 16'd0;
            half_d        = 1'b0;
            unique case (state_q)
                ST_IDLE: begin
                    if (cmd == CMD_START) begin
                        state_d = ST_START1;
                        scl_d   = 1'b1;
                        sda_d   = 1'b0;
                    end
                end
                ST_HOLD: begin
                    unique case (cmd)
                        CMD_WR: begin
                            is_wr_d    = 1'b1;
                            tx_shift_d = {din[6:0], 1'b1};
                            bit_cnt_d  = 4'd0;
                            state_d    = ST_D1;
                            scl_d      = 1'b0;
                            sda_d      = din[7];
                        end
                        CMD_RD: begin
                            is_wr_d   = 1'b0;
                            rd_last_d = din[0];
                            bit_cnt_d = 4'd0;
                            state_d   = ST_D1;
                            scl_d     = 1'b0;
                            sda_d     = 1'b1;
                        end
                        CMD_STOP: begin
                            state_d = ST_STOP1;
                            scl_d   = 1'b0;
                            sda_d   = 1'b0;
                        end
                        CMD_RESTART: begin
                            state_d = ST_RESTART1;
                            scl_d   = 1'b0;
                            sda_d   = 1'b1;
                        end
                        default: ;
                    endcase
                end
                default: ;
            endcase
        end else if (state_q == ST_IDLE || state_q == ST_HOLD) begin
            quarter_cnt_d = 16'd0;
        end else if (tick) begin
            quarter_cnt_d = 16'd0;
            unique case (state_q)
                ST_START1: begin
                    if (!half_q) begin
                        half_d = 1'b1;
                    end else begin
                        half_d  = 1'b0;
                        state_d = ST_HOLD;
                        scl_d   = 1'b0;
                        sda_d   = 1'b0;
                    end
                end
                ST_D1: begin
                    state_d = ST_D2;
                    scl_d   = 1'b1;
                end
                ST_D2: begin
                    if (bit_cnt_q < ACK_BIT)
                        rx_shift_d = {rx_shift_q[6:0], sda_sync_q};
                    else if (is_wr_q)
                        ack_d = ~sda_sync_q;
                    state_d = ST_D3;
                end
                ST_D3: begin
                    state_d = ST_D4;
                    scl_d   = 1'b0;
                end
                ST_D4: begin
                    if (bit_cnt_q == ACK_BIT) begin
                        if (!is_wr_q)
                            dout_d = rx_shift_q;
                        state_d = ST_HOLD;
                    end else begin
                        bit_cnt_d = bit_cnt_q + 4'd1;
                        if (is_wr_q) begin
                            tx_shift_d = {tx_shift_q[6:0], 1'b1};
                            sda_d      = tx_shift_q[7];
                        end else if (bit_cnt_d == ACK_BIT) begin
                            sda_d = rd_last_q;
                        end
                        state_d = ST_D1;
                    end
                end
                ST_STOP1: begin
                    state_d = ST_STOP2;
                    scl_d   = 1'b1;
                    sda_d   = 1'b0;
                end
                ST_STOP2: begin
                    if (!half_q) begin
                        half_d = 1'b1;
                    end else begin
                        half_d  = 1'b0;
                        state_d = ST_STOP3;
                        scl_d   = 1'b1;
                        sda_d   = 1'b1;
                    end
                end
                ST_STOP3: begin
                    if (!half_q) begin
                        half_d = 1'b1;
                    end else begin
                        half_d  = 1'b0;
                        state_d = ST_IDLE;
                        scl_d   = 1'b1;
                        sda_d   = 1'b1;
                    end
                end
                ST_RESTART1: begin
                    state_d = ST_RESTART2;
                    scl_d   = 1'b1;
                    sda_d   = 1'b1;
                end
                ST_RESTART2: begin
                    if (!half_q) begin
                        half_d = 1'b1;
                    end else begin
                        // Fall into a START (SDA low while SCL high).
                        half_d  = 1'b0;
                        state_d = ST_START1;
                        scl_d   = 1'b1;
                        sda_d   = 1'b0;
                    end
                end
                default: ;
            endcase
        end else begin
            quarter_cnt_d = quarter_cnt_q + 16'd1;
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state_q       <= ST_IDLE;
            quarter_cnt_q <= 16'd0;
            half_q        <= 1'b0;
            bit_cnt_q     <= 4'd0;
            tx_shift_q    <= 8'd0;
            rx_shift_q    <= 8'd0;
            is_wr_q       <= 1'b0;
            rd_last_q     <= 1'b0;
            dout          <= 8'd0;
            ack           <= 1'b0;
            scl_o         <= 1'b1;
            sda_o         <= 1'b1;
        end else begin
            state_q       <= state_d;
            quarter_cnt_q <= quarter_cnt_d;
            half_q        <= half_d;
            bit_cnt_q     <= bit_cnt_d;
            tx_shift_q    <= tx_shift_d;
            rx_shift_q    <= rx_shift_d;
            is_wr_q       <= is_wr_d;
            rd_last_q     <= rd_last_d;
            dout          <= dout_d;
            ack           <= ack_d;
            scl_o         <= scl_d;
            sda_o         <= sda_d;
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
    logic [15:0] dvsr_reg;
    logic        wr_cmd;
    logic [7:0]  rx_byte;
    logic        ack_bit;
    logic        ready_bit;

    // Silence unused `read` (reads are combinational on addr only).
    logic unused_read;
    assign unused_read = read;

    assign wr_cmd = cs && write && (addr == 5'd2);

    always_ff @(posedge clk) begin
        if (reset)
            dvsr_reg <= 16'd62;
        else if (cs && write && (addr == 5'd1))
            dvsr_reg <= wr_data[15:0];
    end

    fpro_i2c_master u_master (
        .clk(clk),
        .reset(reset),
        .dvsr(dvsr_reg),
        .wr_cmd(wr_cmd),
        .cmd(wr_data[10:8]),
        .din(wr_data[7:0]),
        .dout(rx_byte),
        .ack(ack_bit),
        .ready(ready_bit),
        .scl_o(i2c_scl_o),
        .sda_o(i2c_sda_o),
        .scl_i(i2c_scl_i),
        .sda_i(i2c_sda_i)
    );

    always_comb begin
        unique case (addr)
            5'd0:    rd_data = {22'd0, ready_bit, ack_bit, rx_byte};
            5'd1:    rd_data = {16'd0, dvsr_reg};
            default: rd_data = 32'd0;
        endcase
    end
endmodule
