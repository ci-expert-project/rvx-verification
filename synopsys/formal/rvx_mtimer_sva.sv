// ==============================================================================
// SVA checker for the RVX machine timer (rvx_mtimer)
// ==============================================================================
// Bound into rvx_mtimer (see bind at the end of this file).
//
// Covers: the register model (CR, MTIMEL/H, MTIMECMPL/H), counting, the timer
// interrupt and the bus handshake.
//
// The checker keeps its own model of the registers, updated only from bus
// writes and from CR.EN, and compares it with the RTL registers and with the
// values the bus reads return.
//
// Register map (word offsets): 0x00 CR (bit 0 = EN), 0x04 MTIMEL, 0x08 MTIMEH,
// 0x0C MTIMECMPL, 0x10 MTIMECMPH. Only aligned full-word writes (strobe 1111)
// take effect.
//
// Reference: RISC-V Privileged Spec, 3.2.1 (mtime / mtimecmp: a timer interrupt
// is pending whenever mtime >= mtimecmp; mtime counts at a constant rate) and
// the RVX documentation (CR.EN enables counting).
// ==============================================================================

module rvx_mtimer_sva (
  input logic         clock,
  input logic         reset,

  input logic [4:0]   rw_address,
  input logic [31:0]  read_data,
  input logic         read_request,
  input logic         read_response,
  input logic [31:0]  write_data,
  input logic [3:0]   write_strobe,
  input logic         write_request,
  input logic         write_response,
  input logic         irq,

  // Internal registers of rvx_mtimer
  input logic         cr_en,
  input logic [63:0]  mtime,
  input logic [63:0]  mtimecmp
);

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset);

  // ----------------------------------------------------------------------------
  // Decoded bus write
  // ----------------------------------------------------------------------------
  logic       aligned;
  logic [2:0] reg_index;
  logic       wr, wr_cr, wr_mtl, wr_mth, wr_cmpl, wr_cmph, any_time_write;

  assign aligned   = rw_address[1:0] == 2'b00;
  assign reg_index = rw_address[4:2];
  assign wr        = write_request && aligned && write_strobe == 4'b1111;
  assign wr_cr     = wr && reg_index == 3'd0;
  assign wr_mtl    = wr && reg_index == 3'd1;
  assign wr_mth    = wr && reg_index == 3'd2;
  assign wr_cmpl   = wr && reg_index == 3'd3;
  assign wr_cmph   = wr && reg_index == 3'd4;
  assign any_time_write = wr_mtl || wr_mth || wr_cmpl || wr_cmph;

  // ----------------------------------------------------------------------------
  // Reference model
  // ----------------------------------------------------------------------------
  // mtime counts only while CR.EN = 1. A write to one half replaces that half;
  // the other half keeps counting (EN = 1) or keeps its value (EN = 0).
  logic        m_en;
  logic [63:0] m_mtime, m_mtimecmp, m_mtime_next_count;
  logic        m_irq;

  assign m_mtime_next_count = m_en ? m_mtime + 64'd1 : m_mtime;

  always_ff @(posedge clock) begin
    if (reset) begin
      m_en       <= 1'b0;
      m_mtime    <= 64'd0;
      m_mtimecmp <= '1;
      m_irq      <= 1'b0;
    end
    else begin
      if (wr_cr)
        m_en <= write_data[0];

      if (wr_mtl)
        m_mtime <= {m_mtime_next_count[63:32], write_data};
      else if (wr_mth)
        m_mtime <= {write_data, m_mtime_next_count[31:0]};
      else
        m_mtime <= m_mtime_next_count;

      if (wr_cmpl) m_mtimecmp[31:0]  <= write_data;
      if (wr_cmph) m_mtimecmp[63:32] <= write_data;

      // The interrupt follows mtime >= mtimecmp one cycle later; it is not
      // updated in a cycle that writes mtime or mtimecmp
      if (!any_time_write)
        m_irq <= m_mtime >= m_mtimecmp;
    end
  end

  // ----------------------------------------------------------------------------
  // Registers and counting
  // ----------------------------------------------------------------------------

  ast_mtimer_cr: assert property (cr_en == m_en);

  // mtime counts while EN = 1 and keeps its value while EN = 0, also when one
  // half is written
  ast_mtimer_mtime: assert property (mtime == m_mtime);

  ast_mtimer_mtimecmp: assert property (mtimecmp == m_mtimecmp);

  // Targeted check of the EN = 0 case: with the timer stopped, only a write to
  // a half of mtime changes mtime, and only that half
  ast_mtimer_stopped_holds: assert property (
    !cr_en && !wr_mtl && !wr_mth |=> mtime == $past(mtime)
  );

  ast_mtimer_stopped_write_low: assert property (
    !cr_en && wr_mtl |=> mtime[63:32] == $past(mtime[63:32])
  );

  ast_mtimer_stopped_write_high: assert property (
    !cr_en && wr_mth |=> mtime[31:0] == $past(mtime[31:0])
  );

  // ----------------------------------------------------------------------------
  // Interrupt
  // ----------------------------------------------------------------------------

  ast_mtimer_irq: assert property (irq == m_irq);

  // With no write for two cycles, irq reflects mtime >= mtimecmp of the
  // previous cycle
  ast_mtimer_irq_compare: assert property (
    !any_time_write |=> irq == $past(mtime >= mtimecmp)
  );

  // ----------------------------------------------------------------------------
  // Bus reads and handshake
  // ----------------------------------------------------------------------------
  logic [31:0] m_read_value;
  logic        m_read_mapped;

  always_comb begin
    m_read_mapped = 1'b1;
    case (reg_index)
      3'd0:    m_read_value = {31'b0, m_en};
      3'd1:    m_read_value = m_mtime[31:0];
      3'd2:    m_read_value = m_mtime[63:32];
      3'd3:    m_read_value = m_mtimecmp[31:0];
      3'd4:    m_read_value = m_mtimecmp[63:32];
      default: begin
        m_read_value  = '0;
        m_read_mapped = 1'b0;
      end
    endcase
  end

  // A read of a register returns its value in the request cycle
  ast_mtimer_read: assert property (
    read_request && aligned && m_read_mapped |=> read_data == $past(m_read_value)
  );

  ast_mtimer_read_response:     assert property (read_request   |=> read_response);
  ast_mtimer_no_read_response:  assert property (!read_request  |=> !read_response);
  ast_mtimer_write_response:    assert property (write_request  |=> write_response);
  ast_mtimer_no_write_response: assert property (!write_request |=> !write_response);

  // ----------------------------------------------------------------------------
  // Covers
  // ----------------------------------------------------------------------------

  cov_mtimer_irq_rises:         cover property (!irq ##1 irq);
  cov_mtimer_count_enabled:     cover property (cr_en ##1 mtime != $past(mtime));
  cov_mtimer_write_low_stopped: cover property (!cr_en && wr_mtl);
  cov_mtimer_write_high_stopped: cover property (!cr_en && wr_mth);
  cov_mtimer_partial_write:     cover property (write_request && aligned && write_strobe != 4'b1111);

endmodule

bind rvx_mtimer rvx_mtimer_sva u_rvx_mtimer_sva (.*);
