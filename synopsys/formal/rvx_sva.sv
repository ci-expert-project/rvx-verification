// ==============================================================================
// SVA checker for the RVX top level (rvx)
// ==============================================================================
// Bound into rvx (see bind at the end of this file).
//
// Covers: interrupt connectivity, bus connectivity (core <-> bus <-> devices),
// clock and reset distribution, the address map and the time CSR source.
//
// Connectivity is checked with hierarchical references to the instances, so a
// wrong or missing connection in rvx.v shows up as a failure. The submodule
// checkers are not part of this run (rvx_formal.f lists only this checker), so
// the run stays fast; each module is verified on its own.
//
// Reference: RVX documentation (docs/hardware.md, memory map) and rvx.v;
// RISC-V Unprivileged Spec, Zicntr (time is a read-only shadow of mtime).
// ==============================================================================

module rvx_sva #(
  parameter MEMORY_SIZE = 8192
) (
  input logic clock,
  input logic reset
);

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset);

  // ----------------------------------------------------------------------------
  // Interrupts
  // ----------------------------------------------------------------------------

  // Timer interrupt: mtimer -> core
  ast_top_irq_timer: assert property (
    rvx_core_instance.irq_timer == rvx_mtimer_instance.irq
  );

  // UART interrupt on fast interrupt 0 (highest priority), others unused
  ast_top_irq_fast: assert property (
    rvx_core_instance.irq_fast == {15'b0, rvx_uart_instance.uart_irq}
  );

  // The UART is acknowledged by the core's response to fast interrupt 0
  ast_top_irq_uart_response: assert property (
    rvx_uart_instance.uart_irq_response == rvx_core_instance.irq_fast_response[0]
  );

  // External and software interrupts are not used and stay at 0
  ast_top_irq_unused: assert property (
    !rvx_core_instance.irq_external && !rvx_core_instance.irq_software
  );

  // ----------------------------------------------------------------------------
  // Bus: core (manager) <-> rvx_bus
  // ----------------------------------------------------------------------------

  ast_top_bus_manager: assert property (
    rvx_bus_instance.manager_rw_address    == rvx_core_instance.rw_address    &&
    rvx_bus_instance.manager_read_request  == rvx_core_instance.read_request  &&
    rvx_bus_instance.manager_write_request == rvx_core_instance.write_request &&
    rvx_bus_instance.manager_write_data    == rvx_core_instance.write_data    &&
    rvx_bus_instance.manager_write_strobe  == rvx_core_instance.write_strobe  &&
    rvx_core_instance.read_data      == rvx_bus_instance.manager_read_data     &&
    rvx_core_instance.read_response  == rvx_bus_instance.manager_read_response &&
    rvx_core_instance.write_response == rvx_bus_instance.manager_write_response
  );

  // ----------------------------------------------------------------------------
  // Bus: rvx_bus <-> devices (index: 0 RAM, 1 UART, 2 MTIMER, 3 GPIO, 4 SPI)
  // ----------------------------------------------------------------------------

  ast_top_bus_ram: assert property (
    rvx_ram_instance.rw_address    == rvx_bus_instance.device_rw_address       &&
    rvx_ram_instance.read_request  == rvx_bus_instance.device_read_request[0]  &&
    rvx_ram_instance.write_request == rvx_bus_instance.device_write_request[0] &&
    rvx_ram_instance.write_data    == rvx_bus_instance.device_write_data       &&
    rvx_ram_instance.write_strobe  == rvx_bus_instance.device_write_strobe     &&
    rvx_bus_instance.device_read_data[0*32 +: 32]  == rvx_ram_instance.read_data      &&
    rvx_bus_instance.device_read_response[0]       == rvx_ram_instance.read_response  &&
    rvx_bus_instance.device_write_response[0]      == rvx_ram_instance.write_response
  );

  ast_top_bus_uart: assert property (
    rvx_uart_instance.rw_address    == rvx_bus_instance.device_rw_address[4:0]  &&
    rvx_uart_instance.read_request  == rvx_bus_instance.device_read_request[1]  &&
    rvx_uart_instance.write_request == rvx_bus_instance.device_write_request[1] &&
    rvx_uart_instance.write_data    == rvx_bus_instance.device_write_data[7:0]  &&
    rvx_bus_instance.device_read_data[1*32 +: 32]  == rvx_uart_instance.read_data      &&
    rvx_bus_instance.device_read_response[1]       == rvx_uart_instance.read_response  &&
    rvx_bus_instance.device_write_response[1]      == rvx_uart_instance.write_response
  );

  ast_top_bus_mtimer: assert property (
    rvx_mtimer_instance.rw_address    == rvx_bus_instance.device_rw_address[4:0]  &&
    rvx_mtimer_instance.read_request  == rvx_bus_instance.device_read_request[2]  &&
    rvx_mtimer_instance.write_request == rvx_bus_instance.device_write_request[2] &&
    rvx_mtimer_instance.write_data    == rvx_bus_instance.device_write_data       &&
    rvx_mtimer_instance.write_strobe  == rvx_bus_instance.device_write_strobe     &&
    rvx_bus_instance.device_read_data[2*32 +: 32]  == rvx_mtimer_instance.read_data      &&
    rvx_bus_instance.device_read_response[2]       == rvx_mtimer_instance.read_response  &&
    rvx_bus_instance.device_write_response[2]      == rvx_mtimer_instance.write_response
  );

  ast_top_bus_gpio: assert property (
    rvx_gpio_instance.rw_address    == rvx_bus_instance.device_rw_address[4:0]  &&
    rvx_gpio_instance.read_request  == rvx_bus_instance.device_read_request[3]  &&
    rvx_gpio_instance.write_request == rvx_bus_instance.device_write_request[3] &&
    rvx_gpio_instance.write_strobe  == rvx_bus_instance.device_write_strobe     &&
    rvx_bus_instance.device_read_data[3*32 +: 32]  == rvx_gpio_instance.read_data      &&
    rvx_bus_instance.device_read_response[3]       == rvx_gpio_instance.read_response  &&
    rvx_bus_instance.device_write_response[3]      == rvx_gpio_instance.write_response
  );

  ast_top_bus_spi: assert property (
    rvx_spi_instance.rw_address    == rvx_bus_instance.device_rw_address[4:0]  &&
    rvx_spi_instance.read_request  == rvx_bus_instance.device_read_request[4]  &&
    rvx_spi_instance.write_request == rvx_bus_instance.device_write_request[4] &&
    rvx_spi_instance.write_data    == rvx_bus_instance.device_write_data[7:0]  &&
    rvx_spi_instance.write_strobe  == rvx_bus_instance.device_write_strobe     &&
    rvx_bus_instance.device_read_data[4*32 +: 32]  == rvx_spi_instance.read_data      &&
    rvx_bus_instance.device_read_response[4]       == rvx_spi_instance.read_response  &&
    rvx_bus_instance.device_write_response[4]      == rvx_spi_instance.write_response
  );

  // ----------------------------------------------------------------------------
  // Clock and reset distribution
  // ----------------------------------------------------------------------------

  ast_top_clock_reset: assert property (
    rvx_core_instance.clock   == clock && rvx_core_instance.reset   == reset &&
    rvx_bus_instance.clock    == clock && rvx_bus_instance.reset    == reset &&
    rvx_ram_instance.clock    == clock && rvx_ram_instance.reset    == reset &&
    rvx_uart_instance.clock   == clock && rvx_uart_instance.reset   == reset &&
    rvx_mtimer_instance.clock == clock && rvx_mtimer_instance.reset == reset &&
    rvx_gpio_instance.clock   == clock && rvx_gpio_instance.reset   == reset &&
    rvx_spi_instance.clock    == clock && rvx_spi_instance.reset    == reset
  );

  // ----------------------------------------------------------------------------
  // Address map
  // ----------------------------------------------------------------------------
  // The map given to rvx_bus must follow the decoder rules verified in
  // rvx_bus_sva (power-of-two sizes, aligned bases, no overlap) and match the
  // documented map (docs/hardware.md).
  localparam int N = 5;
  logic [31:0] map_start [N];
  logic [31:0] map_size  [N];
  logic        map_rules_ok;

  for (genvar i = 0; i < N; i++) begin : g_map
    assign map_start[i] = rvx_bus_instance.device_start_address[i*32 +: 32];
    assign map_size[i]  = rvx_bus_instance.device_region_size[i*32 +: 32];
  end

  always_comb begin
    map_rules_ok = 1'b1;
    for (int i = 0; i < N; i++) begin
      if (map_size[i] == 32'd0 || (map_size[i] & (map_size[i] - 32'd1)) != 32'd0)
        map_rules_ok = 1'b0;
      if ((map_start[i] & (map_size[i] - 32'd1)) != 32'd0)
        map_rules_ok = 1'b0;
      for (int j = i + 1; j < N; j++)
        if ((map_start[j] - map_start[i]) < map_size[i] ||
            (map_start[i] - map_start[j]) < map_size[j])
          map_rules_ok = 1'b0;
    end
  end

  ast_top_map_rules: assert property (map_rules_ok);

  ast_top_map_documented: assert property (
    map_start[0] == 32'h0000_0000 && map_size[0] == MEMORY_SIZE &&    // RAM
    map_start[1] == 32'h8000_0000 && map_size[1] == 32'd16       &&    // UART
    map_start[2] == 32'h8001_0000 && map_size[2] == 32'd32       &&    // Timer
    map_start[3] == 32'h8002_0000 && map_size[3] == 32'd32       &&    // GPIO
    map_start[4] == 32'h8003_0000 && map_size[4] == 32'd32             // SPI
  );

  // ----------------------------------------------------------------------------
  // time CSR source
  // ----------------------------------------------------------------------------
  // Zicntr: time / timeh are read-only shadows of the memory-mapped mtime. The
  // core reads them from real_time_clock, so it must carry mtime.
  ast_top_time_is_mtime: assert property (
    rvx_core_instance.real_time_clock == rvx_mtimer_instance.mtime
  );

  // No covers: the checks above are structural (they hold in every cycle), and
  // covers on the interrupts would need the core to program the timer, or the
  // UART to receive a whole frame, which is far beyond a useful proof depth.

endmodule

bind rvx rvx_sva #(.MEMORY_SIZE(MEMORY_SIZE)) u_rvx_sva (.*);
