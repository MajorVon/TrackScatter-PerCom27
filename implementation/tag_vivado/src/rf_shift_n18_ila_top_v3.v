`timescale 1ns / 1ps

module rf_shift_n18_ila_top (
    input  wire clk_50m,
    input  wire comparator_in,
    output wire rf_sw_out,
    output wire debug_d19_out,
    output wire debug_e19_out,
    output wire debug_bpsk_out
);

    wire clk_50m_buf;
    BUFG clk_buf_i (.I(clk_50m), .O(clk_50m_buf));

    reg [2:0] ila_clk_div = 3'd0;
    wire clk_6m25_buf;
    (* keep = "true", dont_touch = "true" *) reg ila_long_clock_keep = 1'b0;
    BUFG clk_6m25_buf_i (.I(ila_clk_div[2]), .O(clk_6m25_buf));

    always @(posedge clk_6m25_buf)
        ila_long_clock_keep <= ~ila_long_clock_keep;

    reg comparator_meta = 1'b0;
    reg comparator_sync = 1'b0;
    reg packet_enable_prev = 1'b0;
    localparam integer STOP_FILTER_CYCLES = 64;
    localparam integer PREAMBLE_CYCLES = 1800;
    localparam integer OFDM_SYMBOL_CYCLES = 200;
    localparam integer TAG_START_SYMBOL = 13;
    localparam integer TAG_SYMBOL_COUNT = 32;
    localparam integer TAG_BASE_CYCLES = PREAMBLE_CYCLES +
                                         TAG_START_SYMBOL * OFDM_SYMBOL_CYCLES;

    (* keep = "true", dont_touch = "true" *) wire signed [10:0] timing_offset_cycles_vio;
    (* keep = "true", dont_touch = "true" *) wire [31:0] tag_bits_vio;
    vio_timing u_vio_timing (
        .clk(clk_50m_buf),
        .probe_out0(timing_offset_cycles_vio),
        .probe_out1(tag_bits_vio)
    );

    reg signed [10:0] timing_offset_meta = 11'sd0;
    reg signed [10:0] timing_offset_sync = 11'sd0;
    reg signed [10:0] timing_offset_latched = 11'sd0;
    reg [31:0] tag_bits_meta = 32'd0;
    reg [31:0] tag_bits_sync = 32'd0;
    reg [31:0] tag_bits_latched = 32'd0;
    wire signed [31:0] tag_start_cycles_runtime_signed =
        TAG_BASE_CYCLES + timing_offset_latched;
    wire [31:0] tag_start_cycles_runtime = tag_start_cycles_runtime_signed;
    wire [31:0] tag_end_cycles_runtime =
        tag_start_cycles_runtime + TAG_SYMBOL_COUNT * OFDM_SYMBOL_CYCLES;

    reg [6:0] low_qual_count = 7'd0;
    reg packet_enable = 1'b0;
    reg [31:0] packet_cycle_count = 32'd0;
    reg [7:0] tag_symbol_cycle = 8'd0;
    (* mark_debug = "true" *) reg [4:0] tag_symbol_index = 5'd0;
    (* mark_debug = "true" *) reg tag_region_active = 1'b0;
    // Current tag bit for the active OFDM symbol.
    // The full 32-bit template is read from tag_bits_vio, not stored in ILA.
    (* mark_debug = "true" *) reg tag_bit = 1'b0;
    (* mark_debug = "true" *) reg bpsk_phase = 1'b0;
    (* mark_debug = "true" *) reg tag_symbol_boundary = 1'b0;
    (* mark_debug = "true" *) wire shift_enable = packet_enable;
    (* mark_debug = "true" *) reg rf_carrier = 1'b0;
    (* mark_debug = "true" *) wire e19_rf_switch = rf_sw_out;
    (* mark_debug = "true" *) reg d19_sample = 1'b0;
    reg [31:0] d19_high_count = 32'd0;
    (* keep = "true", dont_touch = "true", mark_debug = "true" *) reg [31:0] d19_high_width = 32'd0;
    (* mark_debug = "true" *) reg packet_done_pulse = 1'b0;

    assign debug_d19_out = comparator_sync;
    assign rf_sw_out = shift_enable && (rf_carrier ^ bpsk_phase);
    assign debug_e19_out = rf_sw_out;
    assign debug_bpsk_out = tag_region_active && !bpsk_phase;

    wire tag_end_boundary = packet_enable &&
                            (packet_cycle_count == tag_end_cycles_runtime);

    always @(posedge clk_50m_buf) begin
        ila_clk_div <= ila_clk_div + 1'b1;
        timing_offset_meta <= timing_offset_cycles_vio;
        timing_offset_sync <= timing_offset_meta;
        tag_bits_meta <= tag_bits_vio;
        tag_bits_sync <= tag_bits_meta;
        comparator_meta <= comparator_in;
        comparator_sync <= comparator_meta;
        packet_enable_prev <= packet_enable;
        d19_sample <= comparator_in;
        packet_done_pulse <= 1'b0;
        tag_symbol_boundary <= 1'b0;

        if (!packet_enable) begin
            // Capture VIO only before a packet starts; one packet is stable.
            timing_offset_latched <= timing_offset_sync;
            tag_bits_latched <= tag_bits_sync;
            low_qual_count <= 7'd0;
            packet_enable <= comparator_sync;
            packet_cycle_count <= 32'd0;
            tag_symbol_cycle <= 8'd0;
            tag_symbol_index <= 5'd0;
            tag_region_active <= 1'b0;
            tag_bit <= 1'b0;
            bpsk_phase <= 1'b0;
        end else begin
            if (!comparator_sync) begin
                if (low_qual_count < STOP_FILTER_CYCLES)
                    low_qual_count <= low_qual_count + 1'b1;
                if (low_qual_count >= STOP_FILTER_CYCLES - 1)
                    packet_enable <= 1'b0;
            end else begin
                low_qual_count <= 7'd0;
                packet_enable <= 1'b1;
            end

            if (packet_cycle_count < tag_start_cycles_runtime) begin
                tag_region_active <= 1'b0;
                tag_symbol_cycle <= 8'd0;
                tag_symbol_index <= 5'd0;
                tag_bit <= 1'b0;
                bpsk_phase <= 1'b0;
            end else if (packet_cycle_count < tag_end_cycles_runtime) begin
                tag_region_active <= 1'b1;
                if (packet_cycle_count == tag_start_cycles_runtime) begin
                    tag_symbol_boundary <= 1'b1;
                    tag_symbol_cycle <= 8'd0;
                    tag_symbol_index <= 5'd0;
                    tag_bit <= tag_bits_latched[0];
                    bpsk_phase <= tag_bits_latched[0];
                end else if ((tag_symbol_cycle == OFDM_SYMBOL_CYCLES - 1) &&
                             (tag_symbol_index < TAG_SYMBOL_COUNT - 1)) begin
                    tag_symbol_boundary <= 1'b1;
                    tag_symbol_cycle <= 8'd0;
                    tag_symbol_index <= tag_symbol_index + 1'b1;
                    tag_bit <= tag_bits_latched[tag_symbol_index + 1'b1];
                    bpsk_phase <= tag_bits_latched[tag_symbol_index + 1'b1];
                end else begin
                    tag_symbol_cycle <= tag_symbol_cycle + 1'b1;
                end
            end else begin
                tag_region_active <= 1'b0;
                tag_symbol_cycle <= 8'd0;
                tag_symbol_index <= 5'd0;
                tag_bit <= 1'b0;
                bpsk_phase <= 1'b0;
                if (tag_end_boundary)
                    tag_symbol_boundary <= 1'b1;
            end

            packet_cycle_count <= packet_cycle_count + 1'b1;
        end

        if (packet_enable) begin
            d19_high_count <= d19_high_count + 1'b1;
        end else begin
            if (packet_enable_prev) begin
                d19_high_width <= d19_high_count;
                packet_done_pulse <= 1'b1;
            end
            d19_high_count <= 32'd0;
        end

        if (shift_enable)
            rf_carrier <= ~rf_carrier;
        else
            rf_carrier <= 1'b0;
    end

endmodule
