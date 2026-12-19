/*
 * Copyright 2020 Claude Schwarz
 * Copyright 2020 Niklas Ekström - rewrite in Verilog
 */
module pistorm(
    output reg      PI_TXN_IN_PROGRESS, // GPIO0
    output reg      PI_IPL_ZERO,        // GPIO1
    input   [1:0]   PI_A,       // GPIO[3..2]
    input           PI_CLK,     // GPIO4
    output reg      PI_RESET,   // GPIO5
    input           PI_RD,      // GPIO6
    input           PI_WR,      // GPIO7
    inout   [15:0]  PI_D,       // GPIO[23..8]

    output reg      LTCH_A_0,
    output reg      LTCH_A_8,
    output reg      LTCH_A_16,
    output reg      LTCH_A_24,
    output reg      LTCH_A_OE_n,
    output reg      LTCH_D_RD_U,
    output reg      LTCH_D_RD_L,
    output reg      LTCH_D_RD_OE_n,
    output reg      LTCH_D_WR_U,
    output reg      LTCH_D_WR_L,
    output reg      LTCH_D_WR_OE_n,

    input           M68K_CLK,
    output  reg [2:0] M68K_FC,

    output          M68K_AS_n,
    output reg      M68K_UDS_n,
    output reg      M68K_LDS_n,
    output reg      M68K_RW,

    input           M68K_DTACK_n,
    input           M68K_BERR_n,

    input           M68K_VPA_n,
    output reg      M68K_E,
    output reg      M68K_VMA_n,

    input   [2:0]   M68K_IPL_n,

    inout           M68K_RESET_n,
    inout           M68K_HALT_n,

    input           M68K_BR_n,
    output reg      M68K_BG_n,
    input           M68K_BGACK_n,
    input           M68K_C1,
    input           M68K_C3,
    input           CLK_SEL
  );

  wire c200m = PI_CLK;
  reg [2:0] c7m_sync;


  localparam REG_DATA = 2'd0;
  localparam REG_ADDR_LO = 2'd1;
  localparam REG_ADDR_HI = 2'd2;
  localparam REG_STATUS = 2'd3;

  initial begin
    PI_TXN_IN_PROGRESS <= 1'b0;
    PI_IPL_ZERO <= 1'b0;

    PI_RESET <= 1'b0;

    M68K_FC <= 3'd0;

    M68K_RW <= 1'b1;

    M68K_UDS_n <= 1'b1;
    M68K_LDS_n <= 1'b1;
    LTCH_A_OE_n <= 1'b1;
    LTCH_D_WR_OE_n <= 1'b1;
    LTCH_D_RD_U <= 1'b0;
    LTCH_D_RD_L <= 1'b0;

    M68K_E <= 1'b0;
    M68K_VMA_n <= 1'b1;

    M68K_BG_n <= 1'b1;
  end

  reg [1:0] rd_sync;
  reg [1:0] wr_sync;

  always @(posedge c200m) begin
    rd_sync <= {rd_sync[0], PI_RD};
    wr_sync <= {wr_sync[0], PI_WR};
  end

  wire rd_rising = !rd_sync[1] && rd_sync[0];
  wire wr_rising = !wr_sync[1] && wr_sync[0];

  reg [15:0] status = 16'd0;
  reg [15:0] data_out;
  reg [1:0] berr_sync = 2'b11;
  reg failed = 1'b0, error_pending = 1'b0;
  reg write_error = 1'b0;
  reg external_reset_seen = 1'b0;
  wire fault_read = failed && PI_A == REG_DATA;
  assign PI_D = PI_RD && (PI_A == REG_STATUS || fault_read)
              ? (fault_read ? 16'hffff : data_out) : 16'bz;

  always @(posedge c200m) begin
    if (rd_rising && PI_A == REG_STATUS) begin
      data_out <= {ipl, 8'hbd, status[4], external_reset_seen, write_error, failed, error_pending};
    end
  end

  wire reset_out = !status[1];

  assign M68K_RESET_n = reset_out ? 1'b0 : 1'bz;
  assign M68K_HALT_n = reset_out ? 1'b0 : 1'bz;

  reg op_req = 1'b0;
  reg op_rw = 1'b1;
  reg op_uds_n = 1'b1;
  reg op_lds_n = 1'b1;

  always @(*) begin
    LTCH_D_WR_U <= PI_A == REG_DATA && PI_WR;
    LTCH_D_WR_L <= PI_A == REG_DATA && PI_WR;

    LTCH_A_0 <= PI_A == REG_ADDR_LO && PI_WR;
    LTCH_A_8 <= PI_A == REG_ADDR_LO && PI_WR;

    LTCH_A_16 <= PI_A == REG_ADDR_HI && PI_WR;
    LTCH_A_24 <= PI_A == REG_ADDR_HI && PI_WR;

    LTCH_D_RD_OE_n <= !(PI_A == REG_DATA && PI_RD && !failed);
  end

  reg a0;

  always @(posedge c200m) begin
    // The SE socket supplies C8M directly; do not select the C1/C3 path.
    c7m_sync <= {c7m_sync[1:0], M68K_CLK};
  end

  wire c7m_rising = !c7m_sync[2] && c7m_sync[1];
  wire c7m_falling = c7m_sync[2] && !c7m_sync[1];

  reg [2:0] ipl = 3'd0;
  reg [2:0] ipl_1;
  reg [2:0] ipl_2;

  always @(posedge c200m) begin
    if (c7m_falling) begin
      ipl_1 <= ~M68K_IPL_n;
      ipl_2 <= ipl_1;
    end

    if (ipl_2 == ipl_1)
      ipl <= ipl_2;

    PI_IPL_ZERO <= ipl == 3'd0;
  end

  reg [1:0] reset_sync = 2'b00;
  reg was_released = 1'b0;
  wire resetting = !reset_sync[1];
  always @(posedge c200m) begin
    reset_sync <= {reset_sync[0], M68K_RESET_n};
    PI_RESET <= reset_out || !resetting;
    // Distinguish a new motherboard pulse from our own reset and its
    // release delay. Preserve it across polls and unrelated transfers.
    was_released <= !reset_out && !resetting;
    if (was_released && resetting && !reset_out)
      external_reset_seen <= 1'b1;
    else if (wr_rising && PI_A == REG_STATUS && PI_D[0])
      external_reset_seen <= 1'b0;
  end

  reg [3:0] e_counter = 4'd0;

  always @(posedge c200m) if (c7m_falling) begin
    if (e_counter == 4'd9)
      e_counter <= 4'd0;
    else
      e_counter <= e_counter + 4'd1;
  end

  always @(posedge c200m) if (c7m_falling) begin
    if (e_counter == 4'd9)
      M68K_E <= 1'b0;
    else if (e_counter == 4'd5)
      M68K_E <= 1'b1;
  end

  reg [2:0] state = 3'd0;
  reg armed = 1'b0;
  // Bench-only: decide once when accepting the high address. Never
  // extend the socket transaction or move the write/E strobes.
  reg late_rom = 1'b0;
  reg [2:0] close_pipe = 3'b000;

  // Launch directly from the second sync stage. Arm while C8M is low;
  // overlap the high phase with a hold bit through all wait states.
  // Release the hold only after armed has already dropped.
  reg as_hold = 1'b0;
  always @(posedge c200m)
    as_hold <= armed && (as_hold || c7m_sync[1]);
  assign M68K_AS_n = !(as_hold || (armed && c7m_sync[1]));

  // BERR is held through /AS. Keep the diagnostic across both halves of
  // a longword, but only substitute all ones for the failed transaction.
  always @(posedge c200m) begin
    berr_sync <= {berr_sync[0], M68K_BERR_n};
    if ((armed && !berr_sync[1]) || (resetting && PI_TXN_IN_PROGRESS)) begin
      error_pending <= 1'b1;
      if (!M68K_RW) write_error <= 1'b1;
      failed <= 1'b1;
    end else begin
      if (wr_rising && PI_A == REG_STATUS && PI_D[0]) begin
        error_pending <= 1'b0;
        write_error <= 1'b0;
      end
      if (wr_rising && PI_A == REG_ADDR_LO && !resetting) failed <= 1'b0;
    end
  end

  always @(posedge c200m) begin

    if (wr_rising) begin
      case (PI_A)
        REG_ADDR_LO: if (!resetting) begin
          a0 <= PI_D[0];
          PI_TXN_IN_PROGRESS <= 1'b1;
        end
        REG_ADDR_HI: if (!resetting && PI_TXN_IN_PROGRESS) begin
          op_req <= 1'b1;
          late_rom <= status[4] && PI_D[9:0] == 10'h240;
          op_rw <= PI_D[9];
          op_uds_n <= PI_D[8] ? a0 : 1'b0;
          op_lds_n <= PI_D[8] ? !a0 : 1'b0;
        end
        REG_STATUS: begin
          status <= PI_D;
        end
      endcase
    end

    close_pipe <= {close_pipe[1:0], state == 3'd5 && c7m_rising && late_rom};
    if (close_pipe[2]) begin
      LTCH_D_RD_U <= 1'b0;
      LTCH_D_RD_L <= 1'b0;
    end
    case (state)
      3'd0: begin // S0
        state <= 3'd1;
      end

      3'd1: begin // S1
        // Enable the address a half socket clock before the strobes.
        if (resetting && !armed) begin
          // A reset can split the two host address writes. Discard the
          // incomplete request instead of replaying it after release.
          armed <= 1'b0;
          op_req <= 1'b0;
          LTCH_A_OE_n <= 1'b1;
          M68K_RW <= 1'b1;
          PI_TXN_IN_PROGRESS <= 1'b0;
        end else if (op_req && c7m_falling) begin
          // Consume before the strobes so a short reset cannot replay a write.
          op_req <= 1'b0;
          LTCH_A_OE_n <= 1'b0;
          armed <= 1'b1;
          M68K_RW <= op_rw;
        end
        if (armed && c7m_rising) begin
          if (!resetting && !failed) begin
            LTCH_D_WR_OE_n <= op_rw;
            M68K_UDS_n <= op_rw ? op_uds_n : 1'b1;
            M68K_LDS_n <= op_rw ? op_lds_n : 1'b1;
          end
          state <= 3'd2;
        end
      end
      3'd2: begin // S2
        if (c7m_falling) begin
          if (!resetting && !failed) begin
            M68K_UDS_n <= op_uds_n;
            M68K_LDS_n <= op_lds_n;
          end
          state <= 3'd3;
        end
      end

      3'd3: begin // S3
        if(c7m_rising) begin
          if (failed || !berr_sync[1]) begin
            state <= 3'd6;
          end else if (!M68K_DTACK_n || (!M68K_VMA_n && e_counter == 4'd8)) begin
            state <= 3'd4;

          end
          else begin
            if (!M68K_VPA_n && e_counter == 4'd2) begin
              M68K_VMA_n <= 1'b0;
            end
          end
        end
      end
      3'd4: begin // S4

        LTCH_D_RD_U <= op_rw;
        LTCH_D_RD_L <= op_rw;
        if (c7m_falling) begin
          state <= 3'd5;
        end
      end

      3'd5: begin // S5
        // BBU may acknowledge before CAS. Keep the latch open through S5,
        // then capture while E and the memory strobes are still active.
        if (c7m_rising) begin
          if (!late_rom) begin
            LTCH_D_RD_U <= 1'b0;
            LTCH_D_RD_L <= 1'b0;
          end
          state <= 3'd6;
        end
      end
       
      3'd6: begin // S6
        if (c7m_falling) begin
          armed <= 1'b0;
          state <= 3'd7;
        end
      end
       
      3'd7: begin // S7
        M68K_UDS_n <= 1'b1;
        M68K_LDS_n <= 1'b1;
        // Hold the previous address and write data through S7. GPIO can
        // overwrite either transparent latch as soon as BUSY drops.
        if (c7m_rising) begin
          // The VIA samples a write at E falling. Keep select valid with
          // the address and write data until the following socket edge.
          M68K_VMA_n <= 1'b1;
          LTCH_D_WR_OE_n <= 1'b1;
          LTCH_A_OE_n <= 1'b1;
          M68K_RW <= 1'b1;
          PI_TXN_IN_PROGRESS <= 1'b0;
          state <= 3'd0;
        end
      end
    endcase
  end

endmodule
