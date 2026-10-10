# Test fixtures

`powermetrics-mac16-8.plist` is a real capture from a MacBook Pro (Mac16,8, Apple Silicon M4 Pro),
macOS 27.2, 3 samples of 1 second, NUL separated.

Captured with:

```
sudo powermetrics --samplers cpu_power,gpu_power,ane_power,battery -i 1000 -n 3 --format plist > powermetrics-mac16-8.plist
```

The file has no process names, user names or host names (the `tasks` sampler was not used).

Things the tests rely on:

- Sample 3 has `processor.gpu_energy = 0` but `gpu.gpu_energy = 98`. The parser must read GPU energy from `gpu`.
- `combined_power` does not always include the GPU, so the parser ignores it.
- Energy values are in millijoules, `elapsed_ns` is in nanoseconds.
