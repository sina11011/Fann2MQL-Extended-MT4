# Build Fann2MQL for MT4 using GitHub Actions

This repository includes `.github/workflows/build-mt4-x86.yml`.

## What the workflow does

1. Uses a GitHub-hosted Windows 2022 runner and MSVC v143.
2. Builds the bundled FANN 2.2.0 double-precision DLL and import library as Win32.
3. Builds the Fann2MQL wrapper as Release | Win32 against that freshly-built import library.
4. Verifies both DLLs are x86 and that the new and legacy creation exports exist.
5. Uploads `Fann2MQL.dll` and `fanndouble.dll` as the `Fann2MQL-MT4-Win32-Release` workflow artifact.

## Run it

Push this project to a GitHub repository on `main` or `master`, or open **Actions → Build Fann2MQL for MT4 (Win32) → Run workflow**.

After a successful run, open the workflow run and download the artifact named `Fann2MQL-MT4-Win32-Release`.

## Install in MT4

Copy both DLLs into the terminal's `MQL4\Libraries` directory:

- `Fann2MQL.dll`
- `fanndouble.dll`

The workflow build is not a substitute for the final in-terminal smoke test. Run the supplied MT4 test Expert to verify network creation, dimensions, inference, save and reload on the target terminal.
