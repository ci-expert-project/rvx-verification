// ==============================================================================
// SVA checker for the RVX SPI controller (rvx_spi)
// ==============================================================================
// Bound into rvx_spi (see bind at the end of this file).
//
// Covers: the configuration registers, the chip selects, the transmitted bits
// (MSB first, one per sampling edge of sclk, in the four SPI modes), the number
// of clock edges per byte, reception (end to end, with a loopback assumption),
// the register reads and the bus handshake.
//
// Register map (byte offsets, exact match on rw_address[4:0]):
//   0x00 CPOL, 0x04 CPHA, 0x08 CHIP_SELECT (0xFF = none), 0x0C CLOCK_CONF
//   (divider), 0x10 WDATA (write: send a byte), 0x14 RDATA (last byte
//   received), 0x18 BUSY. Other addresses read 0xDEADBEEF. Writes take effect
//   only with all four strobes set.
//
// SPI modes: data is sampled on the sclk edge that moves sclk to
// !(CPOL ^ CPHA) (mode 0: rising, 1: falling, 2: falling, 3: rising).
//
// Environment: the configuration (CPOL, CPHA, CHIP_SELECT, CLOCK_CONF) is not
// written during a transfer, as the driver is expected to wait for BUSY = 0,
// nor in the cycle right after a WDATA write, when the transfer is pending but
// BUSY still reads 0 (the core cannot issue two bus writes in consecutive
// cycles). A pending transfer with no device selected (CHIP_SELECT = 0xFF)
// waits for a selection, so the configuration may still be written then.
//
// Reference: RVX documentation and rvx_spi.v; SPI modes 0-3.
// ==============================================================================

module rvx_spi_sva #(
  parameter SPI_NUM_CHIP_SELECT = 1
) (
  input logic                            clock,
  input logic                            reset,

  input logic [4:0]                      rw_address,
  input logic [31:0]                     read_data,
  input logic                            read_request,
  input logic                            read_response,
  input logic [7:0]                      write_data,
  input logic [3:0]                      write_strobe,
  input logic                            write_request,
  input logic                            write_response,

  input logic                            sclk,
  input logic                            pico,
  input logic                            poci,
  input logic [SPI_NUM_CHIP_SELECT-1:0]  cs,

  // Internal state of rvx_spi
  input logic                            busy_bit,
  input logic                            tx_start
);

  localparam logic [4:0] REG_CPOL        = 5'h00;
  localparam logic [4:0] REG_CPHA        = 5'h04;
  localparam logic [4:0] REG_CHIP_SELECT = 5'h08;
  localparam logic [4:0] REG_CLOCK_CONF  = 5'h0c;
  localparam logic [4:0] REG_WDATA       = 5'h10;
  localparam logic [4:0] REG_RDATA       = 5'h14;
  localparam logic [4:0] REG_BUSY        = 5'h18;

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset);

  logic wr;
  assign wr = write_request && write_strobe == 4'b1111;

  // ----------------------------------------------------------------------------
  // Configuration register model
  // ----------------------------------------------------------------------------
  logic       m_cpol, m_cpha;
  logic [7:0] m_cs_sel, m_div, m_tx_byte;

  always_ff @(posedge clock) begin
    if (reset) begin
      m_cpol   <= 1'b0;
      m_cpha   <= 1'b0;
      m_cs_sel <= 8'hff;
      m_div    <= 8'h00;
    end
    else if (wr) begin
      case (rw_address)
        REG_CPOL:        m_cpol   <= write_data[0];
        REG_CPHA:        m_cpha   <= write_data[0];
        REG_CHIP_SELECT: m_cs_sel <= write_data;
        REG_CLOCK_CONF:  m_div    <= write_data;
        default: ;
      endcase
    end
  end

  // Byte to send: the last one written to WDATA while no transfer is running
  always_ff @(posedge clock) begin
    if (reset)
      m_tx_byte <= 8'h00;
    else if (wr && rw_address == REG_WDATA && !busy_bit)
      m_tx_byte <= write_data;
  end

  // Environment: no configuration write during a transfer or while one is
  // pending with a device selected
  asm_spi_config_stable: assume property (
    busy_bit || (tx_start && m_cs_sel != 8'hff)
    |-> !(wr && rw_address inside {REG_CPOL, REG_CPHA, REG_CHIP_SELECT, REG_CLOCK_CONF})
  );

  // ----------------------------------------------------------------------------
  // Chip selects (registered): cs[i] is low exactly when CHIP_SELECT == i
  // ----------------------------------------------------------------------------
  logic [SPI_NUM_CHIP_SELECT-1:0] cs_expected;

  always_comb
    for (int i = 0; i < SPI_NUM_CHIP_SELECT; i++)
      cs_expected[i] = !(m_cs_sel == i);

  ast_spi_cs: assert property (cs == $past(cs_expected));

  // ----------------------------------------------------------------------------
  // Transmitted bits
  // ----------------------------------------------------------------------------
  // sclk and pico are registered, so they lag the internal state by one cycle:
  // the transfer as seen on the pins is busy_bit delayed by one cycle.
  logic       xfer_q, xfer_qq, sclk_q, xfer_start, xfer_end, sample_edge;
  logic [7:0] exp_byte;
  logic [3:0] edge_count;

  always_ff @(posedge clock) begin
    if (reset) begin
      xfer_q  <= 1'b0;
      xfer_qq <= 1'b0;
    end
    else begin
      xfer_q  <= busy_bit;
      xfer_qq <= xfer_q;
    end
    sclk_q <= sclk;
  end

  assign xfer_start  = xfer_q && !xfer_qq;
  assign xfer_end    = !xfer_q && xfer_qq;
  assign sample_edge = sclk != sclk_q && sclk == !(m_cpol ^ m_cpha);

  always_ff @(posedge clock) begin
    if (reset) begin
      edge_count <= 4'd0;
      exp_byte   <= 8'h00;
    end
    else if (busy_bit && !xfer_q) begin
      // Transfer starts (pins follow next cycle)
      edge_count <= 4'd0;
      exp_byte   <= m_tx_byte;
    end
    else if (xfer_q && sample_edge)
      edge_count <= edge_count + 4'd1;
  end

  // On each sampling edge, pico carries the next bit, MSB first
  ast_spi_tx_bit: assert property (
    xfer_q && sample_edge |-> edge_count < 4'd8 && pico == exp_byte[3'd7 - edge_count[2:0]]
  );

  // A transfer has exactly 8 sampling edges
  ast_spi_tx_edges: assert property (
    xfer_end |-> edge_count == 4'd8
  );

  // Outside a transfer, sclk rests at CPOL (registered: CPOL of the previous
  // cycle, so a CPOL write shows on sclk one cycle later)
  logic m_cpol_q;

  always_ff @(posedge clock) begin
    if (reset)
      m_cpol_q <= 1'b0;
    else
      m_cpol_q <= m_cpol;
  end

  ast_spi_sclk_idle: assert property (
    !xfer_q && !xfer_qq |-> sclk == m_cpol_q
  );

  // ----------------------------------------------------------------------------
  // Reception (loopback)
  // ----------------------------------------------------------------------------
  // With poci tied to pico, the byte received at the end of a transfer is the
  // byte sent. Checked through a read of RDATA right after the transfer.

  asm_spi_loopback: assume property (poci == pico);

  logic       got_byte;
  logic [7:0] last_sent;

  always_ff @(posedge clock) begin
    if (reset)
      got_byte <= 1'b0;
    else if (xfer_end) begin
      got_byte  <= 1'b1;
      last_sent <= exp_byte;
    end
    else if (xfer_start)
      got_byte <= 1'b0;
  end

  ast_spi_rx_loopback: assert property (
    got_byte && !busy_bit && read_request && rw_address == REG_RDATA
    |=> read_data == {24'b0, $past(last_sent)}
  );

  // ----------------------------------------------------------------------------
  // Register reads and handshake
  // ----------------------------------------------------------------------------
  logic [31:0] m_read_value;
  logic        m_read_checked;

  always_comb begin
    m_read_checked = 1'b1;
    case (rw_address)
      REG_CPOL:        m_read_value = {31'b0, m_cpol};
      REG_CPHA:        m_read_value = {31'b0, m_cpha};
      REG_CHIP_SELECT: m_read_value = {24'b0, m_cs_sel};
      REG_CLOCK_CONF:  m_read_value = {24'b0, m_div};
      REG_BUSY:        m_read_value = {31'b0, busy_bit};
      REG_RDATA: begin                                   // checked above
        m_read_value   = '0;
        m_read_checked = 1'b0;
      end
      default:         m_read_value = 32'hdeadbeef;      // also WDATA
    endcase
  end

  ast_spi_read: assert property (
    read_request && m_read_checked |=> read_data == $past(m_read_value)
  );

  ast_spi_read_response:     assert property (read_request   |=> read_response);
  ast_spi_no_read_response:  assert property (!read_request  |=> !read_response);
  ast_spi_write_response:    assert property (write_request  |=> write_response);
  ast_spi_no_write_response: assert property (!write_request |=> !write_response);

  // ----------------------------------------------------------------------------
  // Covers: a complete transfer in each SPI mode
  // ----------------------------------------------------------------------------

  cov_spi_mode0: cover property (xfer_end && !m_cpol && !m_cpha);
  cov_spi_mode1: cover property (xfer_end && !m_cpol &&  m_cpha);
  cov_spi_mode2: cover property (xfer_end &&  m_cpol && !m_cpha);
  cov_spi_mode3: cover property (xfer_end &&  m_cpol &&  m_cpha);
  cov_spi_divider: cover property (xfer_end && m_div > 8'd1);
  cov_spi_rx_read: cover property (got_byte && !busy_bit && read_request && rw_address == REG_RDATA);

endmodule

bind rvx_spi rvx_spi_sva #(.SPI_NUM_CHIP_SELECT(SPI_NUM_CHIP_SELECT)) u_rvx_spi_sva (.*);
