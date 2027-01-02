# TrackScatter — Implementation, Raw Captures & Evaluation (`implementation/`)

This directory contains:
1. **The backscatter tag FPGA Vivado design** (`tag_vivado/`, Section V-A: EBAZ4205 Zynq-7010 Verilog RTL, XDC constraints, prebuilt `.bit`/`.ltx` bitstream, and VIO Tcl scripts);
2. **Raw experimental captures** (`.pcap` captures from COTS 802.11n NICs and `20 MS/s` baseband IQ `.mat` captures from ADALM-Pluto SDR);
3. **Offline replay** for Figs. 11, 18, 20 and 21 and a **decoder timing benchmark** for Fig. 19.

---

## 1. Directory Layout

```text
implementation/
├── tag_vivado/                 # EBAZ4205 Zynq-7010 Tag FPGA Design (Sec. V-A)
│   ├── README.md                     # Vivado build, JTAG programming & VIO guide
│   ├── src/rf_shift_n18_ila_top_v3.v # 32-symbol BPSK + 25 MHz frequency-shift Verilog RTL
│   ├── constraints/rf_shift_n18_ila.xdc
│   ├── bitstreams/                   # Prebuilt rf_shift_n18_ila_top_v3.bit & .ltx debug probes
│   └── scripts/                      # Core Vivado Tcl scripts (build, program, set_vio)
│
├── src/                        # Shared SDR PHY demodulator, Pairwise Decode core & PCAP helpers
│   ├── decode_sdr_frontend.m         # 802.11n packet detect, CFO/channel est., pilot tracking & demod
│   ├── decode_pd_core.m              # TrackScatter Pairwise Decode (PD) core engine
│   ├── capturePcapLayout.m           # MCS0 24-byte MAC header & BCC tag-window coordinate contract
│   ├── localFindPython.m / localFindTshark.m
│   ├── crop_pdf.m
│   └── mex/                          # C source (packet_detect_first_mex.c) & prebuilt .mexw64
│
├── Fig11/                      # Sec. IV-B: Real COTS NIC direct-payload vs. re-encoded Hamming PMF & BER
├── Fig18/                      # Sec. V-C: Single-symbol modulation BER comparison across 5 systems
├── Fig19/                      # Sec. V-C: Decoding latency vs. tag length (2-8 bits) across 5 systems
├── Fig20/                      # Sec. V-C: Throughput & BER vs. Tx-to-tag distance (0.1, 0.2, 0.3 m)
└── Fig21/                      # Sec. V-C: BER vs. OFDM symbols per tag bit (1, 2, 4)
```

---

## 2. Run a replay

Start each MATLAB block at the repository root. See the [main README](../README.md) for installation and estimated run times. The [tag project](tag_vivado/README.md) is only needed for hardware work.

**Dataset scope.** The bundled recordings support replay of Figs. 11, 18, 20 and 21. To limit download size and storage requirements, we omit the full set of raw LOS and NLOS corridor recordings needed to reproduce Fig. 17.

```matlab
cd implementation/Fig11
run_fig11()
cd ../Fig18
run_fig18()
```

Use `run_fig20()` or `run_fig21()` from the respective experiment folder for the other captures. Each run updates `results/` and redraws the figure. Use the matching `plot_fig*` scripts alone to draw from existing results. Work in a copy if you want to keep the original outputs.

### Inputs and decoding

Each experiment has a `scripts/captures.csv` manifest. Paths in `file` and `reference_file` are relative to its `raw_data/` directory. The manifest specifies the method, capture duration, MCS, starting symbol, OFDM symbols per tag bit (`covered_symbols`) and the transmitted sequence (`truth_bits`). Keep the leading zeros in the bit string. A single recording can feed several methods.

- **Commodity Wi-Fi.** Python extracts the payloads from the PCAP. Fig. 11 uses the standard library. Figs. 18, 20 and 21 also invoke `tshark`. R2D reads the reference payload from a companion file, re-encodes both payloads and compares the resulting coded bits.
- **SDR.** [decode_sdr_frontend.m](src/decode_sdr_frontend.m) detects packets, corrects frequency offsets, estimates the channel and demodulates the 20 MS/s ADALM-Pluto IQ samples. [decode_pd_core.m](src/decode_pd_core.m) compares the two tag hypotheses. PD needs no second receiver. Figs. 18, 20, and 21 can reuse saved PD output when the capture and configuration match.

On Linux or macOS the SDR front end can use `wlanPacketDetect`. To build the optional packet detector with a configured MATLAB C compiler, run the following from the repository root.

```matlab
mex -O -R2018a implementation/src/mex/packet_detect_first_mex.c -outdir implementation/src/mex
```

For PD, the replay scripts decode each raw IQ capture on the first run. They may reuse a matching cached PD result on later runs. To force a fresh decode, pass a new output directory, for example `run_fig18([], fullfile(tempdir, 'trackscatter_fig18_fresh'), false)`. The same output-directory argument is available in `run_fig20` and `run_fig21`.

## 3. Check the replay results

### Fig. 11 — Threshold sweep on the same frames

The [capture manifest](Fig11/scripts/captures.csv) specifies a 20 s recording and a 16-bit tag. Check [the capture counts](Fig11/results/fig11_capture_statistics.csv) for **17,303 target frames**. For each domain, find the minimum `overall_ber` over all rows in the corresponding CSV. The plots show a subset of threshold values.

| Comparison | Threshold at minimum | Minimum BER |
| --- | ---: | ---: |
| [Decoded payloads](Fig11/results/fig11a_ber_data.csv) | 5 | 18.60% |
| [BCC re-encoded payloads](Fig11/results/fig11b_ber_data.csv) | 15 | 1.98% |

The paper reports an empirical threshold of **20**, also recorded in the manifest. On the bundled capture, the re-encoded BER at 20 is **2.00%**. The [analysis script](Fig11/scripts/process_fig11.m) sweeps the full threshold range independently in each domain, so the minimum on this capture occurs at 15.

### Fig. 18 — Single-symbol BER

The [manifest](Fig18/scripts/captures.csv) identifies two recordings. R2D, FreeRider and Twoferscatter share a PCAP with 8 tag bits per packet. PD and RapidRider share an IQ recording with 24 tag bits per packet. In [the measured results](Fig18/results/fig18_measured.csv), use `error_bits / total_bits` for BER. The denominator is `decoded_packets × tag_bits`. For example, PD decodes 488 of 490 target packets, giving 488 × 24 = 11,712 bits.

| Method | Errors / total bits | Replay BER | Paper mean BER |
| --- | ---: | ---: | ---: |
| R2D | 52 / 6,272 | 0.0083 | 0.019 |
| PD | 60 / 11,712 | 0.0051 | 0.004 |
| RapidRider | 56 / 11,712 | 0.0048 | 0.006 |
| FreeRider | 1,578 / 6,272 | 0.2516 | 0.384 |
| Twoferscatter (estimate) | 1,304 / 6,272 | 0.2079 | 0.406 |

For Twoferscatter, [decode_twofer](Fig18/scripts/decode_pcap.py) estimates the number of errors from payload frequencies. The most frequent payload contributes zero errors. Every other packet contributes half the tag length in errors. Fig. 19 separately benchmarks the enumeration decoder.

Figs. 18, 20 and 21 use one run per condition. The relative order of PD and RapidRider in Fig. 18 differs from the paper's multi-run means. Use the replay values above when checking the bundled files.

### Fig. 20 — Transmitter-to-tag distance and throughput calibration

Run `run_fig20()` in `implementation/Fig20/` and compare each method across the three transmitter-to-tag distances in the [replay results](Fig20/results/fig20_measured.csv).

| Distance | R2D BER | PD BER | R2D throughput (kbps) | PD throughput (kbps) |
| ---: | ---: | ---: | ---: | ---: |
| 0.1 m | 0.0108 | 0.0051 | 222.58 | 242.37 |
| 0.2 m | 0.1659 | 0.0056 | 166.94 | 224.56 |
| 0.3 m | 0.3157 | 0.0040 | 82.67 | 215.66 |

In these recordings, PD's BER stays below 0.006 at all three distances. R2D's BER rises as the tag moves farther from the transmitter, and its calibrated throughput falls from 222.58 to 82.67 kbps. The [capture manifest](Fig20/scripts/captures.csv) also shows that PD uses 24 tag bits per packet at 0.1 m and 8 at 0.2 and 0.3 m. These comparisons describe the bundled captures.

The [processing script](Fig20/scripts/process_fig20.m) computes BER from bit counts and scales throughput using [method-specific reference rates](Fig20/scripts/throughput_baselines.csv). For each method and distance, it computes `throughput_kbps` as follows.

```text
capture_rate_pps = target_packets / duration_sec
throughput_kbps = base_kbps * capture_rate_pps / reference_rate_pps
```

For R2D at 0.1 m, 8,640 target packets in 60 s give 144 packets/s. The calibrated result is `242.3664 × 144 / 156.8 ≈ 222.58 kbps`. PD uses 245 packets/s as its reference. Dividing correct bits by the recording duration gives a different quantity.

### Fig. 21 — Repetition

Compare [BER for 1, 2 and 4 symbols per bit](Fig21/results/fig21_plot_data.csv). PD's BER falls from 0.00649 to 0.00323 and then rises to 0.01009. Repetition gives no consistent improvement across these settings.

## 4. Benchmark decoding latency (Fig. 19)

Start each command below at the repository root. Unlike the replay experiments, this benchmark uses saved decoder inputs. Timing depends on the host. The [summary](Fig19/results/timing_fair/fig19_fair_summary.csv) records the input interface, timing scope and source for each method.

- **Default, about 2 min.** From the repository root, run `cd implementation/Fig19; run_fig19()`. This times R2D, PD, RapidRider and FreeRider for 2–8 bits and loads archived Twoferscatter measurements. Expect 35 summary rows.
- **Short, about 10 s.** The following example times all five methods for 2–4 bits and returns 15 rows without replacing the saved results or plot.

```matlab
cd implementation/Fig19
methods = ["R2D","PD","RapidRider","FreeRider","TwoferScatter"];
summary = run_fig19(2:4, 2, methods, struct('numBatches',2,'saveResults',false));
```

- **All five methods over 2–8 bits, about 7 min.** From the repository root, run `cd implementation/Fig19; run_fig19(2:8, 8, ["R2D","PD","RapidRider","FreeRider","TwoferScatter"])` to replace the archived series in the output with fresh timings.
