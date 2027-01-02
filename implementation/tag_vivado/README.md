# TrackScatter Tag FPGA Design (`tag_vivado/`)

This directory contains the core Verilog RTL, physical pin/timing constraints, prebuilt bitstream, and Vivado batch Tcl scripts for the **Xilinx Zynq-7010 (`xc7z010clg400-1`, EBAZ4205)** OFDM backscatter tag prototype (Section V-A).

---

## 1. Directory Layout

```text
tag_vivado/
├── README.md                            # Overview & Vivado usage
├── src/
│   └── rf_shift_n18_ila_top_v3.v        # Top-level Verilog RTL (25 MHz shift + 32-symbol BPSK)
├── constraints/
│   └── rf_shift_n18_ila.xdc             # Pin & 50 MHz clock constraints (N18 clk, D19 env, E19 RF sw)
├── bitstreams/
│   ├── rf_shift_n18_ila_top_v3.bit      # Prebuilt Zynq-7010 bitstream
│   └── rf_shift_n18_ila_top_v3.ltx      # Prebuilt VIO / ILA debug probes
└── scripts/
    ├── build_n18_ila.tcl                # Batch synthesis, place/route & bitstream generation
    ├── program_n18_ila.tcl              # Program prebuilt bitstream over JTAG
    └── set_vio.tcl                      # Configure runtime 32-bit VIO tag sequence & timing offset
```

---

## 2. Usage (Vivado 2018.3+)

```tcl
cd <path-to-Artifact>/implementation/tag_vivado

# 1. Program prebuilt bitstream over JTAG:
source scripts/program_n18_ila.tcl

# 2. Configure 32-bit LSB-first tag pattern online via VIO (e.g., r1 8-bit 10011010 -> 0x00000059):
set argv {0 00000059}; set argc 2; source scripts/set_vio.tcl

# 3. (Optional) Rebuild bitstream and probes from RTL + XDC:
source scripts/build_n18_ila.tcl
```
