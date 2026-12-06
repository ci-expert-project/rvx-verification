// ==============================================================================
// SVA checker for the RVX bus (rvx_bus)
// ==============================================================================
// Bound into rvx_bus (see bind at the end of this file).
//
// Covers: address decoding, unmapped accesses, response routing and the
// pass-through of address, data and strobe.
//
// The address map (device_start_address / device_region_size) is left free,
// constrained only by the rules the decoder needs (power-of-two sizes, aligned
// bases, no overlap), so the proofs hold for every valid map. Whether rvx.v
// uses a valid map is a requirement of the top level.
//
// Reference: RVX documentation and rvx_bus.v (the bus is RVX-specific; the
// RISC-V specifications do not define it).
// ==============================================================================

module rvx_bus_sva #(
  parameter NUM_DEVICES = 1
) (
  input logic                        clock,
  input logic                        reset,

  // Manager side
  input logic [31:0]                 manager_rw_address,
  input logic [31:0]                 manager_read_data,
  input logic                        manager_read_request,
  input logic                        manager_read_response,
  input logic [31:0]                 manager_write_data,
  input logic [3:0]                  manager_write_strobe,
  input logic                        manager_write_request,
  input logic                        manager_write_response,

  // Device side
  input logic [31:0]                 device_rw_address,
  input logic [NUM_DEVICES*32-1:0]   device_read_data,
  input logic [NUM_DEVICES-1:0]      device_read_request,
  input logic [NUM_DEVICES-1:0]      device_read_response,
  input logic [31:0]                 device_write_data,
  input logic [3:0]                  device_write_strobe,
  input logic [NUM_DEVICES-1:0]      device_write_request,
  input logic [NUM_DEVICES-1:0]      device_write_response,

  // Address map
  input logic [NUM_DEVICES*32-1:0]   device_start_address,
  input logic [NUM_DEVICES*32-1:0]   device_region_size
);

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset);

  // ----------------------------------------------------------------------------
  // Reference model: which device owns the current address
  // ----------------------------------------------------------------------------
  // Range check (address - base < size), written independently of the RTL
  // decoder, which uses a mask (address & ~(size - 1) == base). Both agree only
  // when the address map rules below hold. The subtraction wraps modulo 2^32,
  // so a region ending at the top of the address space is handled correctly.
  logic [31:0]            dev_start [NUM_DEVICES];
  logic [31:0]            dev_size  [NUM_DEVICES];
  logic [NUM_DEVICES-1:0] in_region;

  for (genvar i = 0; i < NUM_DEVICES; i++) begin : g_dev
    assign dev_start[i] = device_start_address[i*32 +: 32];
    assign dev_size[i]  = device_region_size[i*32 +: 32];
    assign in_region[i] = (manager_rw_address - dev_start[i]) < dev_size[i];
  end

  // ----------------------------------------------------------------------------
  // Environment assumptions: valid address map
  // ----------------------------------------------------------------------------
  // In rvx.v the map is a set of constants. The decoder needs each region to be
  // a power of two in size and aligned to it, and no two regions to overlap.

  asm_map_stable: assume property (
    $stable(device_start_address) && $stable(device_region_size)
  );

  for (genvar i = 0; i < NUM_DEVICES; i++) begin : g_map
    asm_size_pow2: assume property (
      dev_size[i] != 32'd0 && (dev_size[i] & (dev_size[i] - 32'd1)) == 32'd0
    );

    asm_start_aligned: assume property (
      (dev_start[i] & (dev_size[i] - 32'd1)) == 32'd0
    );

    for (genvar j = i + 1; j < NUM_DEVICES; j++) begin : g_pair
      // Aligned power-of-two regions are disjoint iff neither contains the
      // other's base address
      asm_no_overlap: assume property (
        !((dev_start[j] - dev_start[i]) < dev_size[i]) &&
        !((dev_start[i] - dev_start[j]) < dev_size[j])
      );
    end
  end

  // ----------------------------------------------------------------------------
  // Address decoding
  // ----------------------------------------------------------------------------

  // A request reaches exactly the device that owns the address, and only while
  // the manager requests
  ast_bus_select_read: assert property (
    device_read_request == (in_region & {NUM_DEVICES{manager_read_request}})
  );

  ast_bus_select_write: assert property (
    device_write_request == (in_region & {NUM_DEVICES{manager_write_request}})
  );

  // At most one device is selected at a time
  ast_bus_select_onehot: assert property (
    $onehot0(device_read_request | device_write_request)
  );

  // Address, write data and strobe reach the devices unchanged
  ast_bus_passthrough: assert property (
    device_rw_address   == manager_rw_address &&
    device_write_data   == manager_write_data &&
    device_write_strobe == manager_write_strobe
  );

  // ----------------------------------------------------------------------------
  // Unmapped accesses (design decision: no access fault)
  // ----------------------------------------------------------------------------
  // An access outside every region reaches no device (checked above) and is
  // answered by the bus itself in the next cycle: response = 1, read data = 0.
  // The write is dropped and the manager is not told.

  ast_bus_unmapped_read: assert property (
    manager_read_request && in_region == '0
    |=> manager_read_response && manager_read_data == 32'd0
  );

  ast_bus_unmapped_write: assert property (
    manager_write_request && in_region == '0
    |=> manager_write_response
  );

  // ----------------------------------------------------------------------------
  // Response routing
  // ----------------------------------------------------------------------------
  // The response and read data the manager sees come from the device selected
  // by the request of the previous cycle. With no request (or an unmapped one)
  // in the previous cycle, the bus answers by itself (response = 1, data = 0).
  logic [NUM_DEVICES-1:0] sel_q;
  logic                   exp_read_response;
  logic                   exp_write_response;
  logic [31:0]            exp_read_data;

  always_ff @(posedge clock) begin
    if (reset)
      sel_q <= '0;
    else if (manager_read_request || manager_write_request)
      sel_q <= in_region;
    else
      sel_q <= '0;
  end

  always_comb begin
    exp_read_response  = 1'b1;
    exp_write_response = 1'b1;
    exp_read_data      = 32'd0;
    for (int i = 0; i < NUM_DEVICES; i++) begin
      if (sel_q[i]) begin
        exp_read_response  = device_read_response[i];
        exp_write_response = device_write_response[i];
        exp_read_data      = device_read_data[i*32 +: 32];
      end
    end
  end

  ast_bus_route_response: assert property (
    manager_read_response  == exp_read_response  &&
    manager_write_response == exp_write_response &&
    manager_read_data      == exp_read_data
  );

  // ----------------------------------------------------------------------------
  // Covers - the scenarios above are reachable (not vacuous)
  // ----------------------------------------------------------------------------

  cov_bus_read_first_device: cover property (device_read_request[0]);
  cov_bus_read_last_device:  cover property (device_read_request[NUM_DEVICES-1]);
  cov_bus_write_device:      cover property (|device_write_request);
  cov_bus_unmapped_read:     cover property (manager_read_request && in_region == '0);
  cov_bus_unmapped_write:    cover property (manager_write_request && in_region == '0);

  // Back-to-back requests to two different devices
  cov_bus_switch_device: cover property (
    (manager_read_request && |in_region) ##1
    (manager_read_request && |in_region && in_region != $past(in_region))
  );

  // A device that takes more than one cycle to answer
  cov_bus_wait_state: cover property (
    (manager_read_request && |in_region) ##1 (manager_read_request && !manager_read_response)
  );

endmodule

bind rvx_bus rvx_bus_sva #(.NUM_DEVICES(NUM_DEVICES)) u_rvx_bus_sva (.*);
