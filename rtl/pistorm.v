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
  // SE09: magic status write 5502 probes capability without clearing faults.
  // Upper address stays in U2. Only A43F/A47F tagged word writes can
  // prime a LO->DATA continuation. Normal DATA->LO->HI is unchanged.
  reg probe_pd=0;
  reg probe09 = 0, page09 = 0, pending09 = 0;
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
      data_out <= {ipl, ((probe_pd || stream_pin) ? 8'hbf : probe09 ? 8'hbe : 8'hbd), status[4], external_reset_seen, write_error, failed, error_pending};
    end
  end

  wire reset_out = !status[1];

  assign M68K_RESET_n = reset_out ? 1'b0 : 1'bz;
  assign M68K_HALT_n = reset_out ? 1'b0 : 1'bz;

  reg op_req = 1'b0;
  reg op_rw = 1'b1;
  reg op_uds_n = 1'b1;
  reg op_lds_n = 1'b1;

  reg a0;
  wire pd_read;
  always @(*) begin
    LTCH_D_WR_U <= PI_A == REG_DATA && PI_WR;
    LTCH_D_WR_L <= PI_A == REG_DATA && PI_WR;

    LTCH_A_0 <= PI_A == REG_ADDR_LO && PI_WR;
    LTCH_A_8 <= PI_A == REG_ADDR_LO && PI_WR;

    LTCH_A_16 <= PI_A == REG_ADDR_HI && PI_WR;
    LTCH_A_24 <= PI_A == REG_ADDR_HI && PI_WR;

    LTCH_D_RD_OE_n <= !((PI_A == REG_DATA || pd_read) && PI_RD && !failed);
  end


  always @(posedge c200m) begin
    // The SE socket supplies C8M directly; do not select the C1/C3 path.
    c7m_sync <= {c7m_sync[1:0], M68K_CLK};
  end

  wire c7m_rising = !c7m_sync[2] && c7m_sync[1];
  wire c7m_falling = c7m_sync[2] && !c7m_sync[1];

  // SE-10. A tagged HI follows exact LO. No address increment.
  // Read using port 1 for next, port 0 for final. Writes use port 0.
  // Terminate a write burst via REG_STATUS *before* other Pi writes.
  reg stream_pin=0;
  always @(posedge c200m) begin
    if(reset_out || (wr_rising && (PI_A==REG_STATUS || PI_A==REG_ADDR_LO))) stream_pin<=0;
    else if(pd_in || pd_out) stream_pin<=1;
  end
  reg low_in=0, low_out=0, pd_in=0, pd_out=0, pop=0;
  wire ready_pd = !PI_TXN_IN_PROGRESS && !resetting && !reset_out &&
                  !failed && !error_pending && !write_error && !external_reset_seen;
  assign pd_read = pd_in && PI_A==REG_ADDR_LO;
  wire advance_rd = pop && rd_sync[1] && !rd_sync[0] && ready_pd && pd_in;
  wire advance_wr = wr_rising && PI_A==REG_DATA && pd_out && ready_pd;
  always @(posedge c200m) begin
    if(resetting || reset_out || failed || error_pending || write_error || external_reset_seen) begin
      low_in<=0;low_out<=0;pd_in<=0;pd_out<=0;pop<=0;
    end else begin
      if(rd_rising) pop <= pd_read && ready_pd;
      if(rd_sync[1] && !rd_sync[0]) pop<=0;
      if(wr_rising) begin
        low_in <= PI_A==REG_ADDR_LO && ready_pd && PI_D==16'hf260;
        low_out<= PI_A==REG_ADDR_LO && ready_pd && PI_D==16'hf201;
        pd_in<=PI_A==REG_ADDR_HI && PI_TXN_IN_PROGRESS && low_in && PI_D==16'hb35f;
        pd_out<=advance_wr || (PI_A==REG_ADDR_HI && PI_TXN_IN_PROGRESS && low_out && PI_D==16'hb15f);
      end
    end
  end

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

    // GPIO1 belongs to the single Pi bus owner. During an explicitly
    // tagged burst it is a persistent completion toggle. First byte = 1.
    // Hold through faults, never signal completion on a failed beat.
    // A status write returns this pin to its original IPL function.
    if ((pd_in || pd_out) && !stream_pin) PI_IPL_ZERO <= 0;
    else if (stream_pin) begin
      if (release_bus && !failed && !resetting) PI_IPL_ZERO <= ~PI_IPL_ZERO;
    end else PI_IPL_ZERO <= ipl == 3'd0;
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

  // Registered look-ahead. Update on the same falling enable as E.
  reg via_slot = 0, via_finish = 0;
  always @(posedge c200m) if (c7m_falling) begin
    via_slot <= e_counter == 4'd1;
    via_finish <= !M68K_VMA_n && e_counter == 4'd7;
  end

  // Direct-socket experiment. E is generated here, not by a second CPU.
  reg [6:0] phase = 7'b1;
  reg holding = 0;
  wire [2:0] state = holding ? 7 : phase[6] ? 6 : phase[5] ? 5 :
                     phase[4] ? 4 : phase[3] ? 3 : phase[2] ? 2 :
                     phase[1] ? 1 : 0; // simulation probes only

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

    if (resetting || reset_out || failed || error_pending || write_error) begin
      page09 <= 0;
      pending09 <= 0;
    end else if (wr_rising) begin
      pending09 <= PI_A == REG_ADDR_LO && page09 && !PI_TXN_IN_PROGRESS &&
                   !PI_D[0] && PI_D[14:0] >= 15'h2700 && PI_D[14:0] < 15'h7c80;
      if (PI_A == REG_ADDR_HI)
        page09 <= PI_TXN_IN_PROGRESS && !a0 && (PI_D == 16'ha43f || PI_D == 16'ha47f);
      if (PI_A == REG_STATUS) page09 <= 0;
    end
    if (wr_rising) begin
      case (PI_A)
        REG_DATA: if (pending09 && PI_TXN_IN_PROGRESS && !resetting) begin
          op_req <= 1;
          late_rom <= 0;
          op_rw <= 0;
          op_uds_n <= 0;
          op_lds_n <= 0;
        end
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
          probe09 <= PI_D == 16'h5502;
          probe_pd <= PI_D == 16'h6702;
          status <= PI_D;
        end
      endcase
    end

    close_pipe <= {close_pipe[1:0], phase[5] && c7m_rising && late_rom};
    if (close_pipe[2]) begin
      LTCH_D_RD_U <= 1'b0;
      LTCH_D_RD_L <= 1'b0;
    end
    if (phase[4]) begin
      LTCH_D_RD_U <= op_rw;
      LTCH_D_RD_L <= op_rw;
    end
    if (phase[5] && c7m_rising && !late_rom) begin
      LTCH_D_RD_U <= 0;
      LTCH_D_RD_L <= 0;
    end
    if(advance_rd || advance_wr) begin
      PI_TXN_IN_PROGRESS <= 1;
      op_req <= 1;
    end
    if (cancel || launch) op_req <= 0;
    if (cancel || release_bus) PI_TXN_IN_PROGRESS <= 0;
  end

  // Main cycle. Preserve SE-07 response sampling and fault priority.
  wire cancel = phase[1] && resetting && !armed;
  wire launch = phase[1] && op_req && c7m_falling && !cancel;
  wire start = phase[1] && armed && c7m_rising;
  wire lanes = phase[2] && c7m_falling;
  wire check_ack = phase[3] && c7m_rising;
  wire ack_ready = !M68K_DTACK_n || via_finish;
  wire fault = failed || !berr_sync[1];
  wire finish = phase[6] && c7m_falling;
  wire release_bus = holding && c7m_rising;
  always @(posedge c200m) begin
    // Local one-hot equations, avoiding a priority mux over all transitions.
    phase[0] <= release_bus;
    phase[1] <= phase[0] || (phase[1] && !(armed && c7m_rising));
    phase[2] <= start || (phase[2] && !c7m_falling);
    phase[3] <= lanes || (phase[3] && !(c7m_rising && (fault || ack_ready)));
    phase[4] <= (check_ack && !fault && ack_ready) || (phase[4] && !c7m_falling);
    phase[5] <= (phase[4] && c7m_falling) || (phase[5] && !c7m_rising);
    phase[6] <= (phase[5] && c7m_rising) || (check_ack && fault) ||
                (phase[6] && !c7m_falling);
  end

  // VIA selection is state. Start only at count 2. The registered
  // via_finish flags a selected device at count 8. Hold VMA to S7 exit.
  always @(posedge c200m) begin
    if (check_ack && !fault && M68K_DTACK_n && !M68K_VPA_n && via_slot)
      M68K_VMA_n <= 0;
    if (release_bus) M68K_VMA_n <= 1;
  end

  // Hold to the next socket rise, preserving the original S7 width.
  always @(posedge c200m) begin
    if (finish) holding <= 1;
    if (release_bus) holding <= 0;
  end

  // Independent output enables. An external reset must not replay a write.
  always @(posedge c200m) begin
    if (cancel || release_bus) begin
      LTCH_A_OE_n <= 1;
      M68K_RW <= 1;
    end else if (launch) begin
      LTCH_A_OE_n <= 0;
      M68K_RW <= op_rw;
    end
    if (launch) armed <= 1;
    if (finish || cancel) armed <= 0;
    if (start && !resetting && !failed) begin
      LTCH_D_WR_OE_n <= op_rw;
      M68K_UDS_n <= op_rw ? op_uds_n : 1'b1;
      M68K_LDS_n <= op_rw ? op_lds_n : 1'b1;
    end
    if (lanes && !resetting && !failed) begin
      M68K_UDS_n <= op_uds_n;
      M68K_LDS_n <= op_lds_n;
    end
    if (holding) begin
      M68K_UDS_n <= 1;
      M68K_LDS_n <= 1;
    end
    if (release_bus) LTCH_D_WR_OE_n <= 1;
  end
endmodule
