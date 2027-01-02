# TrackScatter — PerCom 2027 Artifact

[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.25896753.svg)](https://doi.org/10.5281/zenodo.25896753)

**Paper:** *The Validity Trap: Rethinking Codeword Translation for OFDM Backscatter* (PerCom 2027 Paper #265)  
**Authors:** Minjie Feng, Shuang Qiao, Weiqi Wu, Yifan Yang, and Wei Gong (University of Science and Technology of China)  
**Venue:** IEEE International Conference on Pervasive Computing and Communications (PerCom 2027)  
**Requested Badges:** *Code Available, Code Reviewed, Code Reproducible, Dataset Available, Dataset Reviewed, Dataset Reproducible*

---

## 1. Overview & Repository Structure

In OFDM Wi-Fi backscatter, a tag can rotate each data subcarrier to a valid constellation point while violating the binary convolutional code (BCC). The receiver then tries to correct the changes that carry the tag bit. TrackScatter uses the coding constraints to recover one tag bit per OFDM symbol.

The experiments follow Section IV of the artifact paper. The links below open the experiment folders for the corresponding figures and table in the main paper. Section 4 of this README lists the commands and run times.

| Artifact paper | What to check | Main paper experiments |
| --- | --- | --- |
| IV-A. Validity trap | Test the tag mask against the BCC trellis. Check why payload XOR still makes errors at high SNR and how much of the tag pattern survives correction. | [Table I](simulation/Table1/), [Fig. 2](simulation/Fig2/), [Fig. 7](simulation/Fig7/) |
| IV-B. Recode-to-Decode (R2D) | Locate the overlap between payload distance distributions in simulation. On the same recorded frames, compare bit error rate (BER) before and after re-encoding. | [Fig. 10](simulation/Fig10/), [Fig. 11](implementation/Fig11/) |
| IV-B. Pairwise Decode (PD) | Compare the two Viterbi path metrics, then check BER and time to the first decision against offline decoding. | [Fig. 13](simulation/Fig13/), [Fig. 14](simulation/Fig14/), [Fig. 15](simulation/Fig15/) |
| IV-C. Prototype evaluation | Compare single-symbol decoding with repetition, benchmark decoding time as tag length grows, and check BER and throughput at three transmitter-to-tag distances. | [Fig. 18](implementation/Fig18/), [Fig. 21](implementation/Fig21/), [Fig. 19](implementation/Fig19/), [Fig. 20](implementation/Fig20/) |

The [simulation guide](simulation/README.md) explains the trial counts and BER denominators. The [replay guide](implementation/README.md) distinguishes single-capture results from the paper's multi-run averages. Both workflows run on a desktop without radio hardware. The [FPGA tag design](implementation/tag_vivado/README.md) is available for rebuilding the prototype.

```text
Artifact/
├── README.md                     # Overview, requirements, step-by-step instructions & runtime table
├── LICENSE                       # MIT License (software/scripts) & CC BY 4.0 (wireless datasets)
│
├── simulation/                   # [1] 802.11n Backscatter Simulation Framework & Experiments
│   ├── README.md
│   ├── src/                      # Core 802.11n PHY & coding-domain decoders (R2D, PD, baselines)
│   └── Table1, Fig2, Fig7, Fig10, Fig13, Fig14, Fig15/
│
└── implementation/               # [2] Tag FPGA Design, Raw Wireless Captures & Replay Evaluation
    ├── README.md
    ├── tag_vivado/               # EBAZ4205 Zynq-7010 tag Verilog RTL, XDC constraints & bitstream
    ├── src/                      # Shared SDR PHY demodulator, Pairwise Decode core, MEX & helpers
    └── Fig11, Fig18, Fig19, Fig20, Fig21/
```

---

## 2. Hardware, Compute & Software Requirements

- **Computer.** We recommend a four-core CPU, 8 GB of RAM and 1.5 GB of free disk space. The simulation and replay workflows require no GPU, FPGA or radio. Building or programming the tag requires Vivado.
- **MATLAB.** We tested desktop MATLAB R2025b with WLAN Toolbox, Communications Toolbox and Signal Processing Toolbox. Some PHY routines call `wlan.internal.*` functions, so results on other versions may vary. Check your campus license or eligibility for a [MathWorks trial](https://www.mathworks.com/campaigns/products/trials.html). If using MATLAB Online, check toolbox access with `ver`. Use desktop MATLAB for workflows that invoke local executables.
- **PCAP replay.** Install Python 3.9+ (standard library only) for Figs. 11, 18, 20 and 21. Install Wireshark with `tshark` for Figs. 18, 20 and 21. Put the executables on the system path or set `PYTHON_BIN` and `TSHARK_BIN` to their full paths with MATLAB's `setenv`.
- **Optional SDR acceleration.** The repository includes a prebuilt packet detector for 64-bit Windows. On Linux or macOS, use the MATLAB fallback or compile the MEX file as described in the [implementation guide](implementation/README.md).

---

## 3. Step-by-Step Installation & Execution

### Obtain the evaluated version

Download and extract the [v0.1.0 archive on Zenodo](https://doi.org/10.5281/zenodo.25896754) or clone the corresponding Git tag.

```bash
git clone --branch v0.1.0 https://github.com/MajorVon/TrackScatter-PerCom27.git
cd TrackScatter-PerCom27
```

The [Concept DOI](https://doi.org/10.5281/zenodo.25896753) follows the latest release. Use the version DOI or `v0.1.0` tag above to reproduce this artifact paper.

### Check the installation with Table I

Start **each MATLAB block** in the repository root, the directory containing `simulation/` and `implementation/`. Run experiments in a working copy if you want to preserve the bundled outputs. The `run_*` commands can overwrite files in `results/`. The `plot_*` commands regenerate PDFs from saved data.

```matlab
cd simulation/Table1
run_table1(); plot_table1
```

Check [table1.pdf](simulation/Table1/table1.pdf) and the [metrics CSV](simulation/Table1/results/table1_bcc_mask_metrics.csv). For MCS 0–7, `PacketMinPathMetric` should read **8, 12, 4, 28, 6, 26, 16, 11** in order. Each row has `BCCValid = No` in the CSV. With PDF export, this check took 64 s on the first run and 20 s on a repeat run.

### Run a short simulation (Fig. 14)

```matlab
cd simulation/Fig14
run_fig14(100); plot_fig14
```

Compare the online and offline BER curves in `figure14.pdf`. Use `run_fig14(); plot_fig14` for the default sample size. To redraw saved results alone, run `plot_fig14`. See the [simulation guide](simulation/README.md) for trial counts, error definitions and a custom tag-length sweep.

### Replay real captures (Figs. 11 and 18)

```matlab
cd implementation/Fig11
run_fig11()
cd ../Fig18
run_fig18()
```

Both commands generate plots automatically. For Fig. 11, check that the minimum BER across the threshold sweep drops from 18.60% to 1.98% after re-encoding. For Fig. 18, compare the error counts with the [replay guide](implementation/README.md). Fig. 19 uses a separate timing benchmark.

---

## 4. Paper Result Mapping & Expected Run Times

The times below are approximate for an eight-core CPU running MATLAB R2025b. Summing the rows with a warm Table I run gives **19 min 45 s** by default and **6 min 10 s** with short options, including **2 min 15 s** for the seven short simulation experiments. These are estimates from individual runs. Startup, plotting and hardware can change the total.

Run each command from the experiment folder indicated in its row. For scripts with multiple panels, expand the braces, e.g., `plot_fig2a; plot_fig2b`. In the short column, “Default” means the same command and inputs apply.

| Paper Item | Section | Folder & Entry Scripts | Output PDF | Default Run (`run_*`) | Short Run Option |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Table I** | Sec. III-B | `simulation/Table1/run_table1.m`, `plot_table1.m` | `table1.pdf` | `~20 s` | Default (`~20 s`) |
| **Fig. 2(a–b)** | Sec. I | `simulation/Fig2/run_fig2{a,b}.m`, `plot_fig2{a,b}.m` | `figure2{a,b}.pdf` | `~4 min` total | `run_fig2a(4:4:20,100); run_fig2b(4:4:20,100)` (`~30 s`) |
| **Fig. 7(a–b)** | Sec. III-C | `simulation/Fig7/run_fig7.m`, `plot_fig7{a,b}.m` | `figure7{a,b}.pdf` | `~2 min` | `run_fig7('numTrials', 100)` (`~10 s`) |
| **Fig. 10(a–c)** | Sec. IV-B | `simulation/Fig10/run_fig10.m`, `plot_fig10{a,b,c}.m` | `figure10{a,b,c}.pdf` | `~45 s` | `run_fig10('numTrials', 1000)` (`~5 s`) |
| **Fig. 11(a–b)** | Sec. IV-B | `implementation/Fig11/run_fig11.m`, `plot_fig11{a,b}.m` | `figure11{a,b}.pdf` | `~30 s` | Default (`~30 s`) |
| **Fig. 13(a–b)** | Sec. IV-C | `simulation/Fig13/run_fig13.m`, `plot_fig13{a,b}.m` | `figure13{a,b}.pdf` | `~3 min` | `run_fig13(4:2:20, 100)` (`~20 s`) |
| **Fig. 14** | Sec. IV-C | `simulation/Fig14/run_fig14.m`, `plot_fig14.m` | `figure14.pdf` | `~3.5 min` | `run_fig14(100)` (`~25 s`) |
| **Fig. 15** | Sec. IV-C | `simulation/Fig15/run_fig15.m`, `plot_fig15.m` | `figure15.pdf` | `~25 s` | Default (`~25 s`) |
| **Fig. 18** | Sec. V-C | `implementation/Fig18/run_fig18.m`, `plot_fig18.m` | `figure18.pdf` | `~1.5 min` | Default (`~1.5 min`) |
| **Fig. 19** | Sec. V-C | `implementation/Fig19/run_fig19.m`, `plot_fig19.m` | `figure19.pdf` | `~2 min` *(four live)* | `run_fig19(2:4,2,["R2D","PD","RapidRider","FreeRider","TwoferScatter"],struct('numBatches',2,'saveResults',false))` (`~10 s`) |
| **Fig. 20** | Sec. V-C | `implementation/Fig20/run_fig20.m`, `plot_fig20.m` | `figure20.pdf` | `~1 min` | Default (`~1 min`) |
| **Fig. 21** | Sec. V-C | `implementation/Fig21/run_fig21.m`, `plot_fig21.m` | `figure21.pdf` | `~45 s` | Default (`~45 s`) |

### What the experiments reproduce

- **Simulation.** Use the reduced trial counts in Figs. 2, 7, 10, 13 and 14 to check trends. For example, the post-FEC XOR BER in Fig. 2 stays near 0.2 at high SNR. Fewer samples change the estimates and can hide rare errors. The [simulation guide](simulation/README.md) lists the settings.
- **Recorded data.** Figs. 18, 20 and 21 use one capture per method and condition. Individual values and method rankings can differ from the paper's multi-run averages. Fig. 20 scales throughput by a calibrated reference packet rate. See the [implementation guide](implementation/README.md) for the formula and the Fig. 11 threshold sweep.
- **Timing.** The Fig. 19 default run times four decoders over 2–8 bits and loads archived Twoferscatter timings. The short run times all five for 2–4 bits without saving. To time all five over 2–8 bits, run `run_fig19(2:8, 8, ["R2D","PD","RapidRider","FreeRider","TwoferScatter"])` in `implementation/Fig19/` (about 7 min).
- **Dataset scope.** We release selected recordings for Figs. 11, 18, 20 and 21. To limit download size and storage requirements, we omit the full set of raw recordings from the 0–25 m line-of-sight (LOS) and non-line-of-sight (NLOS) corridor measurements. This release does not support reproducing Fig. 17.

---

## 5. Ethics, Human Subjects & Licensing

- **No Human Subjects / PII:** All datasets consist exclusively of controlled over-the-air IEEE 802.11n test frames and baseband IQ waveforms generated in an indoor laboratory environment, involving zero human subjects or personally identifiable information.
- **License:** Software and scripts are released under the **MIT License**; experimental wireless captures (`.pcap`, `.mat`, `.csv`, `.hex`) are released under **CC BY 4.0** (see [`LICENSE`](LICENSE)).