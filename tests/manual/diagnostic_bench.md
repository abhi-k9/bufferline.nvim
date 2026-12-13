# Full tabline diagnostic benchmark

Use a fresh Neovim process per invocation. From the fork root, set `base` to
a separate checkout or an archive containing its `lua/` directory. Both
revisions must run the **same script** from the same disposable directory.

```sh
head=$PWD
base=$(realpath /path/to/baseline)
scratch=$(mktemp -d)
cd "$scratch"
export XDG_CONFIG_HOME="$scratch/config" XDG_DATA_HOME="$scratch/data"
export XDG_CACHE_HOME="$scratch/cache" XDG_STATE_HOME="$scratch/state"
for size in 100 500 1000; do
  for provider in live cached off; do
    for checkout in "$base" "$head" "$head" "$base"; do
      nvim --headless -u NONE -i NONE -l "$head/tests/manual/diagnostic_bench.lua" \
        "$checkout" "$size" "$provider" steady
    done
  done
done
```

The fixture uses 120 columns, distinct file names, icons off and one independent
batch of 100 diagnostics per buffer. It checks ownership before timing. The
active buffer is in the middle. Compare `sha256` for each pair and check
the count assertions before comparing times. Use the per-run median, nearest
rank p95 and min/max, or pool equal-sized runs using the sample arrays. There
are five warm-ups and 25 samples. Garbage collection runs normally.

- `steady` leaves diagnostics unchanged. `disabled` disables the entire
  namespace. `off` as the provider turns the plugin's diagnostic feature off.
- `mixed` splits each batch between two sources and disables the second on
  alternating buffers. `namespace` adds a second source at the active buffer
  and repeatedly changes its enablement.
- `updates` replaces 100 records each frame. `reset` alternates clearing and
  repopulating one buffer. `delete` wipes and recreates a buffer at the same path.
- `restore` replays session events with saved pins, manual order and a changed
  diagnostic batch. It measures the plugin hooks without filesystem or host costs.
- `sparse` gives just the active buffer diagnostics. `collapsed` moves all
  other entries into a hidden group.

`redraw` times the full tabline expression. `with_operation` includes the
producer or session action. Startup and initial cache seeding are outside the
samples. A separate redraw records API calls, visible entries, per-entry
render functions and approximate Lua heap growth with collection paused.
`released_kib` measures the heap released by clearing the published render
state after collection. Neither memory measure includes Neovim's native heap.
The probe restores its instrumentation before exiting.

Append `profile` after `steady` to collect 25 more samples in
`phases_ms`. This pass wraps six functions per redraw. It deliberately
avoids timing per-entry methods, where the timer cost would scale with
buffer count. The normal samples always run before instrumentation.

## Measured results

Linux x86-64, official Neovim 0.13.0 release. The pin was
`05ec8c18828c56ef385cf8e491a5087678c85df8` and the measured runtime was
`d50ddfd5e9f01bff163e6a4e3a73c1b8dd307d72`. Both ran the same benchmark
from the same disposable working directory. The host config was absent.
The pin's absolute times here differ from the host's, so compare the
paired columns within this run.

The later Windows fix in `2ca1b10` handles mixed separators when splitting
duplicate paths. These Linux workloads use distinct names and never split
paths. The separate navigation fixture exercises duplicate prefixes.

Each workload ran in pin, final, final, pin order. Each timing column
pools 50 samples from two processes per revision. Times are milliseconds.
The median averages the two middle samples, p95 is nearest rank, and the
range spans the minimum to maximum. With 50 samples and normal garbage
collection, a single long pause can shift the tail. All four final raw
tabline hashes agreed for each of the 27 workloads.

### Findings and tradeoffs

- On the pin, a single live read deep-copied 100,000 diagnostic records.
  The dense path first counts all severities, then counts disjoint
  buffer/namespace pairs. It falls back to the full read if the inventory
  misses records. It uses the same public APIs for the initial cache seed.
  The small/sparse path pays an extra count to decide which scan to use.
- Diagnostic enablement can change without an event. The cached provider
  still checks each occupied pair on every read. At 1,000 buffers the
  remaining cached work is mostly buffer collection and measurement.
  The default remains live. A single dirty buffer still uses a scoped
  record read to discover namespace additions and removals.
- In the collapsed case only one entry was measured. With 1,000 expanded
  entries and four visible, all 1,000 widths still matter for clipping,
  scrolling and truncation counts. Only four click renderers survive.
  Final layout and serialization took less than 0.4 ms at the median in
  the instrumented pass. Caching that layout across frames risks stale
  mouse targets when names, offsets, options or callback output change.
- At 1,000 buffers the median with live diagnostics fell from 89.90 to
  25.09 ms. With the cache warm it fell from 8.09 to 6.02 ms. The 100-buffer
  median with diagnostics off rose by 0.16 ms. The cached collapsed group's
  p95 rose from 6.41 to 14.31 ms despite a lower median.
- Restoring a session now costs a fresh scan. The first cached frame at
  1,000 buffers rose from 9.84 to 30.03 ms. The fixture repeats a session
  load every frame to isolate that cost. Reusing summaries risks showing
  stale badges on surviving buffers if a loader skipped DiagnosticChanged.
  The lifecycle test reproduces that failure with a warning replacing
  an error. The next ordinary frame can use cached counts again.

### Full redraws

| Buffers | Mode | Workload | Pin median | Pin p95 | Pin range | Final median | Final p95 | Final range |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | live | steady | 6.50 | 11.38 | 5.18–15.40 | 2.00 | 3.56 | 1.68–4.20 |
| 100 | cached | steady | 0.96 | 2.24 | 0.66–3.15 | 0.88 | 1.23 | 0.61–2.70 |
| 100 | off | steady | 0.78 | 2.44 | 0.63–3.09 | 0.94 | 1.38 | 0.61–2.40 |
| 500 | live | steady | 43.79 | 72.40 | 28.03–87.12 | 12.39 | 27.47 | 9.69–31.41 |
| 500 | cached | steady | 3.73 | 12.52 | 3.28–22.99 | 3.54 | 5.60 | 3.10–5.80 |
| 500 | off | steady | 3.83 | 13.55 | 2.98–24.00 | 3.44 | 3.95 | 3.01–4.67 |
| 1000 | live | steady | 89.90 | 170.72 | 60.68–186.62 | 25.09 | 49.61 | 22.10–55.99 |
| 1000 | cached | steady | 8.09 | 29.88 | 6.91–32.14 | 6.02 | 9.54 | 5.31–23.49 |
| 1000 | off | steady | 8.68 | 30.21 | 6.06–56.05 | 6.28 | 15.67 | 5.55–22.00 |
| 1000 | live | updates | 97.62 | 183.29 | 59.83–203.36 | 28.33 | 66.48 | 23.58–84.90 |
| 1000 | cached | updates | 9.80 | 26.88 | 7.11–49.19 | 6.03 | 8.56 | 5.32–8.65 |
| 1000 | live | disabled | 98.41 | 149.18 | 58.45–168.00 | 27.97 | 33.57 | 23.26–61.09 |
| 1000 | cached | disabled | 8.13 | 29.10 | 6.30–33.76 | 5.87 | 6.83 | 5.61–10.92 |
| 1000 | live | mixed | 100.30 | 159.75 | 63.73–173.67 | 31.76 | 64.59 | 26.18–101.87 |
| 1000 | cached | mixed | 11.75 | 39.63 | 6.89–57.98 | 6.70 | 16.07 | 5.70–31.78 |
| 1000 | live | namespace | 92.43 | 152.84 | 61.96–154.89 | 29.39 | 56.85 | 26.69–69.33 |
| 1000 | cached | namespace | 8.66 | 22.09 | 6.86–46.90 | 6.32 | 6.72 | 5.77–8.98 |
| 1000 | live | reset | 88.74 | 149.50 | 60.27–152.13 | 26.16 | 58.70 | 22.71–65.93 |
| 1000 | cached | reset | 9.68 | 43.71 | 6.82–63.90 | 5.98 | 8.75 | 5.49–22.21 |
| 1000 | live | delete | 92.32 | 151.37 | 60.60–154.26 | 28.98 | 51.75 | 23.70–65.25 |
| 1000 | cached | delete | 9.26 | 25.57 | 6.73–46.02 | 6.31 | 8.49 | 5.38–23.14 |
| 1000 | live | restore | 94.17 | 163.12 | 58.09–172.44 | 28.11 | 63.20 | 23.60–87.40 |
| 1000 | cached | restore | 9.84 | 31.55 | 6.86–44.08 | 30.03 | 67.45 | 23.81–107.30 |
| 1000 | live | sparse | 7.56 | 18.40 | 6.07–20.39 | 6.83 | 12.77 | 5.56–16.79 |
| 1000 | cached | sparse | 8.03 | 20.31 | 5.96–24.58 | 6.61 | 9.38 | 5.67–12.45 |
| 1000 | live | collapsed | 85.76 | 152.28 | 55.77–166.00 | 25.96 | 50.76 | 21.02–134.33 |
| 1000 | cached | collapsed | 5.21 | 6.41 | 4.00–6.70 | 4.38 | 14.31 | 3.65–17.28 |

### Operation plus redraw

| Buffers | Mode | Workload | Pin median | Pin p95 | Pin range | Final median | Final p95 | Final range |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1000 | live | updates | 98.12 | 183.77 | 60.35–204.48 | 28.93 | 67.18 | 24.06–92.88 |
| 1000 | cached | updates | 10.34 | 27.60 | 7.53–49.88 | 6.48 | 9.18 | 5.69–9.47 |
| 1000 | live | namespace | 92.95 | 153.18 | 62.28–155.25 | 29.74 | 57.16 | 26.98–69.74 |
| 1000 | cached | namespace | 8.92 | 23.09 | 7.04–47.51 | 6.53 | 7.03 | 5.93–9.43 |
| 1000 | live | reset | 89.11 | 150.12 | 60.46–152.88 | 26.56 | 58.92 | 22.93–66.12 |
| 1000 | cached | reset | 10.23 | 46.09 | 7.29–83.24 | 6.25 | 8.98 | 5.59–22.85 |
| 1000 | live | delete | 93.06 | 152.00 | 61.51–155.03 | 29.66 | 54.25 | 24.35–66.14 |
| 1000 | cached | delete | 10.16 | 26.56 | 7.26–48.79 | 6.88 | 9.64 | 5.85–23.81 |
| 1000 | live | restore | 96.04 | 164.78 | 59.16–174.13 | 29.31 | 64.42 | 24.61–88.50 |
| 1000 | cached | restore | 11.26 | 32.94 | 7.71–45.43 | 31.55 | 70.23 | 24.89–108.92 |

### Separate allocation and call probes

| 1,000 buffers | Revision | Lua allocation (MiB) | Released (MiB) | Render closures | get | count | is_enabled |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| live | Pin | 49.10 | 3.23 | 1000 | 1 | 0 | 1000 |
| live | Final | 4.99 | 0.48 | 4 | 0 | 1001 | 1000 |
| cached | Pin | 3.63 | 3.23 | 1000 | 0 | 0 | 1000 |
| cached | Final | 1.27 | 0.48 | 4 | 0 | 0 | 1000 |
| off | Pin | 3.18 | 2.78 | 1000 | 0 | 0 | 0 |
| off | Final | 1.37 | 0.58 | 5 | 0 | 0 | 0 |

### Instrumented redraw phases

Each row uses a separate 25-frame pass after the normal samples and warm-up. Timings are inclusive. Collection includes diagnostic aggregation, and the final tabline includes section partitioning and clipping. Clipping includes assembly of the visible entries. The phase times overlap and cannot be added.

| Mode | Inclusive phase | Pin median | Pin p95 | Pin range | Final median | Final p95 | Final range |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| live | Diagnostics | 79.211 | 134.845 | 56.614–154.018 | 21.312 | 24.751 | 18.787–43.649 |
| live | Buffer collection | 84.923 | 139.385 | 61.006–158.403 | 25.575 | 32.502 | 22.817–47.870 |
| live | Grouping and sorting | 0.212 | 0.281 | 0.115–0.312 | 0.165 | 0.263 | 0.101–1.903 |
| live | Partition by active entry | 0.025 | 0.053 | 0.019–0.067 | 0.022 | 0.055 | 0.016–0.085 |
| live | Clip and assemble | 0.222 | 0.351 | 0.158–0.650 | 0.227 | 0.331 | 0.167–0.856 |
| live | Layout and serialization | 0.309 | 0.453 | 0.232–0.902 | 0.336 | 0.455 | 0.240–1.160 |
| cached | Diagnostics | 0.137 | 0.334 | 0.113–0.575 | 0.079 | 0.119 | 0.051–0.125 |
| cached | Buffer collection | 4.094 | 8.443 | 3.349–14.556 | 3.463 | 5.930 | 2.897–6.019 |
| cached | Grouping and sorting | 0.152 | 1.329 | 0.092–1.666 | 0.188 | 0.667 | 0.086–0.692 |
| cached | Partition by active entry | 0.028 | 0.071 | 0.018–0.100 | 0.020 | 0.051 | 0.012–0.067 |
| cached | Clip and assemble | 0.153 | 0.220 | 0.125–0.757 | 0.158 | 0.330 | 0.121–0.340 |
| cached | Layout and serialization | 0.242 | 0.333 | 0.171–1.058 | 0.215 | 0.433 | 0.166–0.625 |

### Follow-up comparison

A separate pass compared the first implementation at
`775df75d8911c9dae18b91a82ed2317c045bf615` with the final runtime above.
This isolates the combined effect of handling suppressed events, reducing
filename and duplicate work, and delaying suffix segments until clipping.
The same script ran in first, final, final, first order with 50 samples per
column. Raw hashes matched across all four runs for each of these 12 cases.
Values are median / p95 (minimum–maximum) in milliseconds. Compare the
paired columns here separately from the host-pin measurements.

Allocation at 1,000 buffers fell from 5.18 to 4.99 MiB live, 1.46 to
1.27 MiB cached and 1.56 to 1.37 MiB with diagnostics off. The cached
1,000-buffer median barely changed and its p95 rose. The 500-buffer
baseline varied between processes, so the size of that speedup may vary.

| Buffers | Mode | Workload | First | Final |
| ---: | --- | --- | ---: | ---: |
| 100 | cached | steady | 0.97 / 2.04 (0.62–2.95) | 0.95 / 1.36 (0.62–2.63) |
| 100 | off | steady | 1.00 / 2.13 (0.66–2.59) | 0.99 / 2.20 (0.62–2.70) |
| 500 | cached | steady | 5.29 / 8.37 (3.43–8.80) | 3.65 / 5.15 (3.12–5.30) |
| 500 | off | steady | 7.72 / 9.03 (3.48–10.85) | 4.20 / 6.08 (3.24–6.35) |
| 1000 | cached | steady | 6.30 / 12.49 (5.88–23.63) | 6.28 / 14.01 (5.57–24.69) |
| 1000 | off | steady | 6.39 / 8.13 (5.92–27.30) | 6.22 / 12.00 (5.35–24.09) |
| 100 | live | steady | 2.10 / 4.04 (1.76–5.13) | 2.14 / 4.75 (1.82–5.86) |
| 500 | live | steady | 12.48 / 30.01 (9.96–51.50) | 11.93 / 28.63 (9.77–30.27) |
| 1000 | live | steady | 27.95 / 64.61 (23.20–67.80) | 26.39 / 57.47 (22.80–71.00) |
| 1000 | cached | restore | 27.92 / 63.78 (22.95–65.18) | 27.26 / 62.88 (23.43–71.48) |
| 1000 | cached | sparse | 6.72 / 9.32 (5.88–9.51) | 6.13 / 8.91 (5.53–9.79) |
| 1000 | cached | collapsed | 4.09 / 5.72 (3.76–18.54) | 3.99 / 8.04 (3.57–32.59) |
