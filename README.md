# Fann2MQL Extended for MetaTrader 4

An x86-compatible extension of the Fann2MQL wrapper for MetaTrader 4 (MT4), based on FANN 2.2.0.

## Project goals

- Preserve the existing Fann2MQL API where practical.
- Add an array-based network-construction API so networks can use an arbitrary number of layers.
- Support the target architecture:

  `256 → 128 → 64 → 32 → 16 → 8 → 4`

- Build and validate a 32-bit Windows DLL suitable for 32-bit MT4.
- Automate reproducible builds with GitHub Actions.
- Include MT4-side examples and diagnostic tests.

## Repository layout

The source archives and project files will be added after their contents and dependencies have been inspected.

Planned layout:

```text
Fann2MQL-Extended-MT4/
├── Fann2MQL/                 # Fann2MQL wrapper source
├── FANN-2.2.0-Source/        # FANN source
├── MQL4/                     # MT4 include files and test experts
├── Tests/                    # Native and MT4 diagnostics
├── .github/workflows/        # Windows x86 build workflow
└── README.md
```

## Build status

**Not built yet.** A successful GitHub Actions run and verification of the resulting DLL architecture, exported symbols, and runtime dependencies are required before a binary is considered ready for MT4.

## Target network

The intended standard fully-connected network has seven layers: 256 inputs, five hidden layers (128, 64, 32, 16, 8), and four outputs.

The four outputs are reserved for the best Buy expiry/probability and best Sell expiry/probability. The decision layer can select one direction or return no signal.

## Dependencies and licensing

FANN and Fann2MQL source files, their original notices, and all required build dependencies must be reviewed before redistribution or publication. This repository is private while that review is pending.
