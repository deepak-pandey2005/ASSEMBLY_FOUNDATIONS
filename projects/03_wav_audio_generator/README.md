# Project 03: Polyphonic WAV Synthesizer (Pure x86-64 Assembly)

A standalone command-line audio synthesizer that generates complete, multi-tone RIFF/WAVE audio files from mathematical algorithms in pure assembly.

---

## 🎵 Features
- **44-Byte Standard RIFF/WAVE Header**:
  - Dynamically calculates file and subchunk sizes.
  - Linear PCM, $44.1\text{ kHz}$ sampling rate, 16-bit signed audio depth, stereo 2-channel sound.
- **Waveform Synthesis Engine**:
  - Dual-frequency chord generation (harmonizing tonic + fifth).
  - Exponential decay envelope ($ADSR$) to simulate piano/guitar string plucks.
  - Generates `output.wav` playable directly by `aplay`, `vlc`, or any browser/media player.

---

## 🛠️ Build and Run

```bash
# Build synthesizer
make

# Generate audio file
make run

# Clean artifacts
make clean
```


---

## 🔬 Byte-by-Byte Diagrams & Optimization Variants

### 1. 44-Byte RIFF/WAVE Header & Stereo Frame Layout
```text
0..3   "RIFF" | 4..7 ChunkSize (352836) | 8..11 "WAVE" | 12..15 "fmt "
16..19 16     | 20..21 1 (PCM)          | 22..23 2 (Stereo) | 24..27 44100 Hz
28..31 176400 | 32..33 4 (BlockAlign)   | 34..35 16 (Bits)  | 36..39 "data"
40..43 352800 | 44..352843 [ L_i16 (2B LE) | R_i16 (2B LE) ] x 88,200
```

### 2. Side-by-Side Files
- `synth_unopt.asm`: Baseline with 5 hardware `div`/`idiv` instructions per frame.
- `synth_opt.asm`: Zero-division phase counters + fixed-point reciprocal multiply + `cmov` branchless polarity + single contiguous `sys_write`.
- `synth_ref.c`: Side-by-side C reference (`gcc -O3 -march=native`).
