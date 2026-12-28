// ==============================================================================
// SVA checker for the RVX GPIO (rvx_gpio)
// ==============================================================================
// Bound into rvx_gpio (see bind at the end of this file).
//
// Covers: the register model (IN, OE, OUT, CLR, SET), the pins and the bus
// handshake. The checker keeps its own model of OE and OUT, updated only from
// bus writes, and compares it with the pins and with the bus reads.
//
// Register map (word offsets): 0x00 IN (read only), 0x04 OE, 0x08 OUT,
// 0x0C CLR (write: OUT &= ~data), 0x10 SET (write: OUT |= data). CLR and SET
// read as 0. Only aligned full-word writes (strobe 1111) take effect.
//
// Reference: RVX documentation and rvx_gpio.v.
// ==============================================================================

module rvx_gpio_sva #(
  parameter GPIO_WIDTH = 1
) (
  input logic                   clock,
  input logic                   reset,

  input logic [4:0]             rw_address,
  input logic [31:0]            read_data,
  input logic                   read_request,
  input logic                   read_response,
  input logic [GPIO_WIDTH-1:0]  write_data,
  input logic [3:0]             write_strobe,
  input logic                   write_request,
  input logic                   write_response,

  input logic [GPIO_WIDTH-1:0]  gpio_input,
  input logic [GPIO_WIDTH-1:0]  gpio_oe,
  input logic [GPIO_WIDTH-1:0]  gpio_output
);

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset);

  logic       aligned, wr;
  logic [2:0] reg_index;

  assign aligned   = rw_address[1:0] == 2'b00;
  assign reg_index = rw_address[4:2];
  assign wr        = write_request && aligned && write_strobe == 4'b1111;

  // ----------------------------------------------------------------------------
  // Reference model of OE and OUT
  // ----------------------------------------------------------------------------
  logic [GPIO_WIDTH-1:0] m_oe, m_out;

  always_ff @(posedge clock) begin
    if (reset) begin
      m_oe  <= '0;
      m_out <= '0;
    end
    else if (wr) begin
      case (reg_index)
        3'd1: m_oe  <= write_data;               // OE
        3'd2: m_out <= write_data;               // OUT
        3'd3: m_out <= m_out & ~write_data;      // CLR
        3'd4: m_out <= m_out | write_data;       // SET
        default: ;
      endcase
    end
  end

  // ----------------------------------------------------------------------------
  // Pins
  // ----------------------------------------------------------------------------

  ast_gpio_oe:     assert property (gpio_oe == m_oe);
  ast_gpio_output: assert property (gpio_output == m_out);

  // ----------------------------------------------------------------------------
  // Bus reads and handshake
  // ----------------------------------------------------------------------------
  logic [31:0] m_read_value;
  logic        m_read_mapped;

  always_comb begin
    m_read_mapped = 1'b1;
    m_read_value  = '0;
    case (reg_index)
      3'd0: m_read_value[GPIO_WIDTH-1:0] = gpio_input;   // IN
      3'd1: m_read_value[GPIO_WIDTH-1:0] = m_oe;         // OE
      3'd2: m_read_value[GPIO_WIDTH-1:0] = m_out;        // OUT
      3'd3, 3'd4: ;                                      // CLR, SET read as 0
      default: m_read_mapped = 1'b0;
    endcase
  end

  // A read returns the register value (IN: the pins) of the request cycle
  ast_gpio_read: assert property (
    read_request && aligned && m_read_mapped |=> read_data == $past(m_read_value)
  );

  ast_gpio_read_response:     assert property (read_request   |=> read_response);
  ast_gpio_no_read_response:  assert property (!read_request  |=> !read_response);
  ast_gpio_write_response:    assert property (write_request  |=> write_response);
  ast_gpio_no_write_response: assert property (!write_request |=> !write_response);

  // ----------------------------------------------------------------------------
  // Covers
  // ----------------------------------------------------------------------------

  cov_gpio_set:       cover property (wr && reg_index == 3'd4 && write_data != '0);
  cov_gpio_clr:       cover property (wr && reg_index == 3'd3 && write_data != '0);
  cov_gpio_output_on: cover property (gpio_oe != '0 && gpio_output != '0);
  cov_gpio_read_in:   cover property (read_request && aligned && reg_index == 3'd0 && gpio_input != '0);

endmodule

bind rvx_gpio rvx_gpio_sva #(.GPIO_WIDTH(GPIO_WIDTH)) u_rvx_gpio_sva (.*);
