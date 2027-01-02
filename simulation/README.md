# TrackScatter — Simulation Framework (`simulation/`)

The IEEE 802.11n simulator in `src/` lets you follow a tag bit through Wi-Fi error correction and compare how TrackScatter's two decoders recover it. Use the figure numbers from the main paper to select an experiment.

- **Validity trap (Table I and Figs. 2, 7).** Check that all eight minimum path metrics are positive. Then compare the errors in decoded payloads with the similarity of coded bits before and after correction.
- **Recode-to-Decode (Fig. 10).** Locate the overlap between the distance distributions for tag bits 0 and 1. Continue with the [Fig. 11 replay](../implementation/Fig11/) to test re-encoding on recorded frames.
- **Pairwise Decode (Figs. 13–15).** Check how the correct and incorrect path metrics separate as SNR increases. Compare online and offline decoding on BER, time to first decision and total decoding time.

---

## 1. Directory Layout

```text
simulation/
├── src/                      # Core 802.11n OFDM backscatter simulation framework
│   ├── BackscatterSimConfig.m                # Configuration struct builder
│   ├── Simulation.m                          # Unified Monte Carlo simulation driver
│   ├── simPrepare.m                          # 802.11n HT-Mixed packet & PHY setup
│   ├── simTrial.m                            # Symbol-level 180° phase modulation, AWGN & sync/equalization
│   ├── runDecoder.m                          # Unified decoder dispatcher
│   ├── wlanHTDataRecoverRecodeToDecode.m     # TrackScatter Recode-to-Decode (R2D)
│   ├── wlanHTDataRecoverHardPDecoder.m       # TrackScatter Pairwise Decode (PD)
│   ├── wlanHTDataRecoverCrcEnuDecoder.m      # Single-receiver CRC-enumeration baseline
│   ├── wlanHTDataRecoverStandSoftDecoder.m   # Standard soft BCC Wi-Fi decoder baseline
│   ├── helperFrequencyOffset.m / htNoiseEstimate.m
│   └── crop_pdf.m
├── Table1/                   # Sec. III-B: MCS 0-7 punctured difference-trellis min path metrics
├── Fig2/                     # Sec. I: Dual-receiver XOR & single-receiver CRC-enumeration BER vs. SNR
├── Fig7/                     # Sec. III-C: Coded-bit similarity across modulation orders & coding rates
├── Fig10/                    # Sec. IV-B: Three-stage Hamming-distance distributions
├── Fig13/                    # Sec. IV-C: Viterbi path metric vs. SNR for tag bits 0 and 1
├── Fig14/                    # Sec. IV-C: Online Pairwise Decode vs. offline DP BER vs. SNR
└── Fig15/                    # Sec. IV-C: First-bit & full-sequence decoding latency vs. tag length
```

---

## 2. Reproduce a figure

Start in the repository root in MATLAB. The [main README](../README.md) lists software requirements, entry points and run times in Sections 2–4. Each experiment reads and writes its own `results/` directory. Use a working copy to keep the bundled outputs intact.

For Fig. 14, run a short comparison of online Pairwise Decode (PD) and offline dynamic programming on the same packets.

```matlab
cd simulation/Fig14
run_fig14(100); plot_fig14
```

Inspect [the summary CSV](Fig14/results/fig14_pd_dp_ber_summary.csv) and `figure14.pdf`. Each SNR point uses 100 packets × 8 tag bits = 800 attempted bits. A packet detection, coded-bit extraction or decoding failure counts as eight errors for both methods. The CSV reports each failure count separately. Use `plot_fig14` alone to redraw the current CSV, or `run_fig14(); plot_fig14` to restore the default sample size.

| Paper item | Default trials per setting | Short trials | What to inspect |
| --- | ---: | ---: | --- |
| Fig. 2 | 500 | 100 | Post-FEC XOR BER stays near 0.2 at high SNR. CRC search struggles at low SNR. |
| Fig. 7 | 1,000 | 100 | Compare coded-bit similarity across modulations and puncturing rates. |
| Fig. 10 | 10,000 | 1,000 | Compare Hamming-distance distributions before and after payload decoding. |
| Fig. 13 | 1,000 | 100 | At high SNR the correct and incorrect path metrics approach 0 and 6, respectively. |
| Fig. 14 | 1,000 | 100 | Both BER curves fall with SNR and remain close overall. |

The paper used 10,000 packets per SNR for Figs. 13 and 14. Short runs show the overall trend. They can miss rare errors at high SNR, and the maximum difference between curves can change. Table I and Fig. 15 use the same commands for both run lengths. In Fig. 15, compare time to first decision separately from total decoding time.

## 3. Customize a simulation

This optional example varies tag length while keeping PD, MCS 0 and an SNR of 12 dB fixed. Start again at the repository root. The simulation returns one result per length in the MATLAB workspace.

```matlab
cd simulation; addpath('src')
cfg = BackscatterSimConfig();
cfg.decoder = 'PairwiseDecode';
cfg.MCS = 0; cfg.SNR = 12;
rng(7);
lengths = [4 8 16];
for k = 1:numel(lengths)
    cfg.tagData_len = lengths(k);
    results(k) = Simulation(cfg);
end
disp(struct2table(results))
```

[BackscatterSimConfig.m](src/BackscatterSimConfig.m) defaults to 100 trials, one OFDM symbol per tag bit (`N_tbps = 1`) and a zero-based start index of 13. Set `cfg.numTrials` for a larger sample. Pass one scalar tag length per call. Keep the seed, length order and trial count together when comparing runs.

### Interpret the counters

[Simulation.m](src/Simulation.m) checks the decoder's `usable` flag and whether it returned enough tag bits. Inspect the following fields together.

| Field | Definition |
| --- | --- |
| `attempts` | Number of trials attempted for this length. |
| `usableTrials` | Number that pass the usability and bit-count checks. |
| `tagBER` | Errors over bits in usable trials. The function returns 1 when no trial is usable. |
| `tagBERAttempt` | Errors over all attempted bits, counting every bit of an unusable trial as an error. |

The Fig. 14 script uses its own paired comparison and the attempted-bit denominator described above. The custom sweep varies tag length at one SNR and answers a different question.

### Compare or add decoders

Set `cfg.decoder = 'RecodeToDecode'` for R2D and keep `cfg.receiverMode = 'auto'` to generate a reference branch. PD uses only the backscattered waveform. For a new tag decoder, follow the PD branch in [runDecoder.m](src/runDecoder.m). Return `tagBits`, `usable`, `success` and `totalTime`, and register its name in `isDirectTagDecoder` in [Simulation.m](src/Simulation.m). If the decoder needs a reference waveform, set `cfg.receiverMode = 'RecodeToDecode'` or extend the selection logic in [simTrial.m](src/simTrial.m).
