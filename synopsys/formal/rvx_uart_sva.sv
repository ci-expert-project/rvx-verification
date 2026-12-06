// ==============================================================================
// SVA checker for the RVX UART (rvx_uart)
// ==============================================================================
// Bound into rvx_uart (see bind at the end of this file).
//
// Covers: the transmit frame (start bit, 8 data bits LSB first, stop bit, each
// bit lasting one bit period), the READY flag, reception, the receive
// interrupt, the register reads and the bus handshake.
//
// Register map (byte offsets, exact match on rw_address[4:0]):
//   0x00 WDATA (write: send a byte if the transmitter is idle)
//   0x04 RDATA (read: last byte received; reading it clears the interrupt)
//   0x08 READY (read: bit 0 = transmitter idle)
//   0x0C RXSTATUS (read: bit 0 = byte received, interrupt pending)
//
// Bit period: the RTL holds each bit for CYCLES_PER_BAUD + 1 cycles
// (CYCLES_PER_BAUD = CLOCK_FREQUENCY / UART_BAUD_RATE). The formal run uses a
// small CYCLES_PER_BAUD (rvx_uart_formal.f) so frames fit the proof depth; the
// logic does not depend on its value.
//
// Reception is checked end to end with a loopback assumption (uart_rx is
// uart_tx): every byte the transmitter sends must be received unchanged. This
// covers well-formed frames only; noisy lines and framing errors are not
// checked.
//
// rvx_uart ignores requests in the first cycle after reset (reset_internal =
// reset | reset_reg), so the checker is disabled while reset_internal is high.
//
// Reference: RVX documentation and rvx_uart.v; UART framing 8N1.
// ==============================================================================

module rvx_uart_sva #(
  parameter CLOCK_FREQUENCY = 50000000,
  parameter UART_BAUD_RATE  = 9600
) (
  input logic         clock,
  input logic         reset,
  input logic         reset_internal,

  input logic [4:0]   rw_address,
  input logic [31:0]  read_data,
  input logic         read_request,
  input logic         read_response,
  input logic [7:0]   write_data,
  input logic         write_request,
  input logic         write_response,

  input logic         uart_rx,
  input logic         uart_tx,
  input logic         uart_irq,
  input logic         uart_irq_response,

  // Internal state of rvx_uart
  input logic [3:0]   rx_bit_counter,
  input logic         rx_active,
  input logic [7:0]   rx_data
);

  localparam int CPB        = CLOCK_FREQUENCY / UART_BAUD_RATE;
  localparam int BIT_CYCLES = CPB + 1;
  localparam int RX_WINDOW  = 11 * BIT_CYCLES;

  localparam logic [4:0] REG_WDATA    = 5'h00;
  localparam logic [4:0] REG_RDATA    = 5'h04;
  localparam logic [4:0] REG_READY    = 5'h08;
  localparam logic [4:0] REG_RXSTATUS = 5'h0c;

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset_internal);

  // ----------------------------------------------------------------------------
  // Transmitter reference model
  // ----------------------------------------------------------------------------
  // A write to WDATA while idle starts a frame of 10 bits: start (0), the 8
  // data bits LSB first, stop (1). Each bit lasts BIT_CYCLES cycles. A write
  // while a frame is being sent is ignored.
  logic        m_tx_active;
  logic [7:0]  m_tx_byte;
  logic [3:0]  m_tx_bit;
  logic [31:0] m_tx_cycle;
  logic        m_tx_line;
  logic        tx_accept;

  assign tx_accept = write_request && rw_address == REG_WDATA && !m_tx_active;

  always_ff @(posedge clock) begin
    if (reset_internal)
      m_tx_active <= 1'b0;
    else if (tx_accept) begin
      m_tx_active <= 1'b1;
      m_tx_byte   <= write_data;
      m_tx_bit    <= 4'd0;
      m_tx_cycle  <= 32'd0;
    end
    else if (m_tx_active) begin
      if (m_tx_cycle < CPB)
        m_tx_cycle <= m_tx_cycle + 32'd1;
      else begin
        m_tx_cycle <= 32'd0;
        if (m_tx_bit == 4'd9)
          m_tx_active <= 1'b0;
        else
          m_tx_bit <= m_tx_bit + 4'd1;
      end
    end
  end

  always_comb begin
    if (!m_tx_active)          m_tx_line = 1'b1;                  // idle
    else if (m_tx_bit == 4'd0) m_tx_line = 1'b0;                  // start
    else if (m_tx_bit == 4'd9) m_tx_line = 1'b1;                  // stop
    else                       m_tx_line = m_tx_byte[m_tx_bit - 4'd1];
  end

  // The transmit line follows the frame bit by bit
  ast_uart_tx_frame: assert property (uart_tx == m_tx_line);

  // READY reads 1 exactly when no frame is being sent
  ast_uart_ready: assert property (
    read_request && rw_address == REG_READY
    |=> read_data == {31'b0, $past(!m_tx_active)}
  );

  // ----------------------------------------------------------------------------
  // Receiver (loopback)
  // ----------------------------------------------------------------------------

  asm_uart_loopback: assume property (uart_rx == uart_tx);

  logic rx_idle;
  assign rx_idle = rx_bit_counter == 4'd0 && !rx_active;

  // A byte sent while the receiver is idle and no byte is pending is received
  // unchanged, with the interrupt raised, within one frame
  property p_uart_rx_byte;
    logic [7:0] b;
    (tx_accept && rx_idle && !uart_irq, b = write_data)
    |-> ##[1:RX_WINDOW] (uart_irq && rx_data == b);
  endproperty

  ast_uart_rx_byte: assert property (p_uart_rx_byte);

  // ----------------------------------------------------------------------------
  // Receive interrupt
  // ----------------------------------------------------------------------------
  logic rdata_read;
  assign rdata_read = read_request && rw_address == REG_RDATA;

  // The interrupt stays until the core acknowledges it or reads RDATA
  ast_uart_irq_holds: assert property (
    uart_irq && !uart_irq_response && !rdata_read |=> uart_irq
  );

  ast_uart_irq_clears: assert property (
    uart_irq && (uart_irq_response || rdata_read) |=> !uart_irq
  );

  // ----------------------------------------------------------------------------
  // Register reads and handshake
  // ----------------------------------------------------------------------------

  ast_uart_read_rdata: assert property (
    rdata_read |=> read_data == {24'b0, $past(rx_data)}
  );

  ast_uart_read_rxstatus: assert property (
    read_request && rw_address == REG_RXSTATUS |=> read_data == {31'b0, $past(uart_irq)}
  );

  // Any other address (including WDATA) reads 0
  ast_uart_read_other: assert property (
    read_request && !(rw_address inside {REG_RDATA, REG_READY, REG_RXSTATUS})
    |=> read_data == 32'd0
  );

  ast_uart_read_response:     assert property (read_request   |=> read_response);
  ast_uart_no_read_response:  assert property (!read_request  |=> !read_response);
  ast_uart_write_response:    assert property (write_request  |=> write_response);
  ast_uart_no_write_response: assert property (!write_request |=> !write_response);

  // ----------------------------------------------------------------------------
  // Covers
  // ----------------------------------------------------------------------------

  cov_uart_frame_sent:   cover property (m_tx_active ##1 !m_tx_active);
  cov_uart_byte_received: cover property (!uart_irq ##1 uart_irq);
  cov_uart_write_busy:   cover property (write_request && rw_address == REG_WDATA && m_tx_active);
  cov_uart_irq_ack:      cover property (uart_irq && uart_irq_response);

endmodule

bind rvx_uart rvx_uart_sva #(
  .CLOCK_FREQUENCY(CLOCK_FREQUENCY), .UART_BAUD_RATE(UART_BAUD_RATE)
) u_rvx_uart_sva (.*);
