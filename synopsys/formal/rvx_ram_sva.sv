// ==============================================================================
// SVA checker for the RVX RAM (rvx_ram)
// ==============================================================================
// Bound into rvx_ram (see bind at the end of this file).
//
// Covers: data integrity (a read returns the last bytes written), byte strobes,
// the request/response handshake and accesses beyond the memory size.
//
// Data integrity uses a symbolic address: the tool picks any word address in
// the first cycle after reset and keeps it, and the checker holds a shadow copy
// of that word, byte by byte, with a valid bit per byte (set when the byte is
// written). One proof then covers every address of the memory.
//
// rvx_ram ignores requests in the first cycle after reset (reset_internal =
// reset | reset_reg), so the checker is disabled while reset_internal is high.
//
// Reference: RVX documentation and rvx_ram.v (RVX-specific memory interface).
// ==============================================================================

module rvx_ram_sva #(
  parameter MEMORY_SIZE = 8192
) (
  input logic         clock,
  input logic         reset,
  input logic         reset_internal,

  input logic [31:0]  rw_address,
  input logic [31:0]  read_data,
  input logic         read_request,
  input logic         read_response,
  input logic [31:0]  write_data,
  input logic [3:0]   write_strobe,
  input logic         write_request,
  input logic         write_response
);

  localparam int WORDS = MEMORY_SIZE / 4;

  default clocking cb @(posedge clock); endclocking
  default disable iff (reset_internal);

  logic in_range;
  assign in_range = rw_address < MEMORY_SIZE;

  // ----------------------------------------------------------------------------
  // Symbolic word address and shadow copy
  // ----------------------------------------------------------------------------
  logic [29:0] sym_word;
  logic        sym_chosen;
  logic [31:0] shadow;
  logic [3:0]  shadow_valid;
  logic [31:0] shadow_mask;
  logic        sym_access;

  // Chosen from rw_address (a free input) in the first cycle after reset, then
  // kept constant. Restricted to addresses inside the memory.
  always_ff @(posedge clock) begin
    if (reset)
      sym_chosen <= 1'b0;
    else if (!sym_chosen) begin
      sym_word   <= rw_address[31:2];
      sym_chosen <= 1'b1;
    end
  end

  assign sym_access = sym_chosen && sym_word < WORDS && rw_address[31:2] == sym_word;

  // Writes inside the memory update the shadow byte by byte. Writes beyond the
  // memory must not change any valid location, so they never update it.
  always_ff @(posedge clock) begin
    if (reset_internal)
      shadow_valid <= 4'b0000;
    else if (write_request && in_range && sym_access) begin
      for (int b = 0; b < 4; b++) begin
        if (write_strobe[b]) begin
          shadow[8*b +: 8] <= write_data[8*b +: 8];
          shadow_valid[b]  <= 1'b1;
        end
      end
    end
  end

  assign shadow_mask = {{8{shadow_valid[3]}}, {8{shadow_valid[2]}},
                        {8{shadow_valid[1]}}, {8{shadow_valid[0]}}};

  // ----------------------------------------------------------------------------
  // Data integrity and byte strobes
  // ----------------------------------------------------------------------------

  // A read returns, for every byte written since reset, the last value written
  // to it (only the bytes enabled in write_strobe change). A write in the same
  // cycle as the read takes effect after it (read-before-write).
  ast_ram_data_integrity: assert property (
    read_request && in_range && sym_access
    |=> ((read_data ^ $past(shadow)) & $past(shadow_mask)) == 32'd0
  );

  // A read beyond the memory returns 0
  ast_ram_out_of_range_read: assert property (
    read_request && !in_range |=> read_data == 32'd0
  );

  // ----------------------------------------------------------------------------
  // Handshake: fixed latency of one cycle
  // ----------------------------------------------------------------------------

  // Written as implications so the check only starts in cycles outside reset
  ast_ram_read_response: assert property (
    read_request |=> read_response
  );

  ast_ram_no_read_response: assert property (
    !read_request |=> !read_response
  );

  ast_ram_write_response: assert property (
    write_request |=> write_response
  );

  ast_ram_no_write_response: assert property (
    !write_request |=> !write_response
  );

  // ----------------------------------------------------------------------------
  // Covers
  // ----------------------------------------------------------------------------

  // Write a byte and read it back from the symbolic address
  cov_ram_write_then_read: cover property (
    (write_request && in_range && sym_access) ##[1:$] (read_request && sym_access)
  );

  // Partial write (not every byte enabled), then a read of the same word
  cov_ram_partial_write: cover property (
    (write_request && in_range && sym_access && write_strobe != 4'b1111 &&
     write_strobe != 4'b0000) ##[1:$] (read_request && sym_access)
  );

  // Out-of-range accesses
  cov_ram_out_of_range_read:  cover property (read_request && !in_range);
  cov_ram_out_of_range_write: cover property (write_request && !in_range);

endmodule

bind rvx_ram rvx_ram_sva #(.MEMORY_SIZE(MEMORY_SIZE)) u_rvx_ram_sva (.*);
