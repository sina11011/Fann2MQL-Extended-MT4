# Fann2MQL extended wrapper (MT4 x86)

This source adds `f2M_create_standard_array` while retaining the original
`f2M_create_standard` export. The array API accepts 2..64 layer sizes.

Example network:

```text
256 -> 128 -> 64 -> 32 -> 16 -> 8 -> 4
```

MQL4 declaration (in `MQL/Fann2MQL.mqh`):

```mql4
int f2M_create_standard_array(int num_layers, int& layer_sizes[]);
```

Example call:

```mql4
int layers[7];
layers[0]=256;
layers[1]=128;
layers[2]=64;
layers[3]=32;
layers[4]=16;
layers[5]=8;
layers[6]=4;
int network=f2M_create_standard_array(7,layers);
```

## Build for MetaTrader 4

- Open `Fann2MQL/Fann2MQL.vcxproj` in Visual Studio 2010.
- Select **Release | Win32** (MT4 is 32-bit).
- The project links against `FANN-2.2.0-Source/bin/fanndouble.lib` and includes
  headers from `FANN-2.2.0-Source/src/include`.
- Copy both the resulting `Fann2MQL.dll` and
  `FANN-2.2.0-Source/bin/fanndouble.dll` into the MT4 `MQL4/Libraries` folder.
- Copy `MQL/Fann2MQL.mqh` into `MQL4/Include`.
- Copy `MQL/Test_Fann2MQL_7Layer.mq4` into `MQL4/Experts`, compile it, and
  attach it to a chart to run the architecture smoke test.

The original wrapper used Intel TBB for `f2M_run_parallel` and
`f2M_train_parallel`. This MT4 build removes the TBB SDK/runtime dependency:
those two legacy exports are retained as sequential compatibility functions.
The separate Win32 thread-based functions remain in the source.

The supplied `tbb.dll` identifies itself as Intel TBB 2018.0, while the original
project settings refer to a TBB 3.0-era directory layout. This source therefore
does not link against that mismatched TBB runtime.

**Build status:** source changes and project references are prepared. A Windows
DLL build has not been run in this Linux environment; the resulting DLL must
be compiled in Visual Studio and then tested in MT4.
