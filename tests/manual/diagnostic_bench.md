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
`c793a7e45b2382eaeedaf141c53dcad115acf8fa`. Both ran the same benchmark
from the same disposable working directory. The host config was absent.
The pin's absolute times here differ from the host's, so compare the
paired columns within this run.

Each workload ran in pin, local, local, pin order. Each timing column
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
- Cached medians rose at 100 and 500 buffers. The 100-buffer run with
  diagnostics off also got slower. At 1,000 buffers cached restoration
  rose from 9.39 to 26.52 ms. Rebuilding once on SessionLoadPost handles
  session producers that skipped DiagnosticChanged. The lifecycle test
  reproduces a stale error badge on the pin when a warning replaces it.
  The benchmark repeats restoration every frame to isolate that cost.

### Full redraws

| Buffers | Mode | Workload | Pin median | Pin p95 | Pin range | Local median | Local p95 | Local range |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | live | steady | 6.96 | 11.33 | 5.38–20.46 | 2.23 | 9.83 | 1.86–17.20 |
| 100 | cached | steady | 0.88 | 2.01 | 0.68–2.87 | 1.05 | 1.94 | 0.67–2.64 |
| 100 | off | steady | 0.74 | 1.63 | 0.60–3.23 | 0.93 | 1.56 | 0.63–2.25 |
| 500 | live | steady | 45.48 | 95.07 | 27.59–130.33 | 11.82 | 26.68 | 9.40–31.20 |
| 500 | cached | steady | 3.82 | 7.25 | 3.35–24.10 | 4.66 | 6.24 | 3.29–6.46 |
| 500 | off | steady | 7.61 | 12.85 | 3.02–18.28 | 5.12 | 6.55 | 3.26–6.84 |
| 1000 | live | steady | 95.71 | 138.53 | 58.15–194.91 | 24.84 | 47.10 | 22.04–62.82 |
| 1000 | cached | steady | 9.40 | 25.45 | 6.48–51.15 | 6.40 | 19.67 | 5.56–23.40 |
| 1000 | off | steady | 7.08 | 33.72 | 5.92–51.33 | 6.32 | 12.17 | 5.90–22.30 |
| 1000 | live | updates | 98.50 | 152.88 | 61.05–164.83 | 26.48 | 66.17 | 21.71–68.53 |
| 1000 | cached | updates | 8.38 | 35.02 | 6.92–56.17 | 6.33 | 7.56 | 6.08–8.62 |
| 1000 | live | disabled | 87.38 | 140.58 | 57.77–157.74 | 25.47 | 55.81 | 22.69–73.16 |
| 1000 | cached | disabled | 8.76 | 26.20 | 6.10–48.25 | 6.13 | 7.27 | 5.75–7.54 |
| 1000 | live | mixed | 99.04 | 168.95 | 57.79–211.90 | 38.21 | 74.75 | 25.41–105.41 |
| 1000 | cached | mixed | 10.23 | 43.36 | 6.89–71.10 | 7.60 | 13.08 | 6.21–44.90 |
| 1000 | live | namespace | 95.97 | 139.62 | 59.61–142.64 | 29.22 | 67.21 | 24.95–71.95 |
| 1000 | cached | namespace | 8.20 | 44.08 | 7.03–57.21 | 6.19 | 7.19 | 5.62–7.53 |
| 1000 | live | reset | 91.93 | 159.16 | 58.44–202.34 | 27.25 | 66.25 | 22.81–151.54 |
| 1000 | cached | reset | 8.70 | 28.84 | 6.73–39.40 | 7.03 | 9.76 | 5.97–10.90 |
| 1000 | live | delete | 94.47 | 150.93 | 59.44–180.90 | 27.72 | 50.48 | 23.01–107.13 |
| 1000 | cached | delete | 7.92 | 23.66 | 7.02–66.16 | 6.76 | 8.56 | 5.79–10.88 |
| 1000 | live | restore | 97.55 | 140.89 | 58.25–171.47 | 26.42 | 62.67 | 23.33–71.84 |
| 1000 | cached | restore | 9.39 | 13.88 | 6.78–44.38 | 26.52 | 59.76 | 22.86–78.14 |
| 1000 | live | sparse | 7.37 | 18.55 | 6.01–23.04 | 6.86 | 10.08 | 5.92–12.90 |
| 1000 | cached | sparse | 8.02 | 18.66 | 6.06–68.06 | 6.76 | 9.52 | 5.77–10.16 |
| 1000 | live | collapsed | 86.65 | 129.45 | 56.73–157.12 | 24.82 | 59.32 | 19.89–63.81 |
| 1000 | cached | collapsed | 4.88 | 6.43 | 4.01–7.92 | 4.34 | 11.68 | 3.99–49.21 |

### Operation plus redraw

| Buffers | Mode | Workload | Pin median | Pin p95 | Pin range | Local median | Local p95 | Local range |
| ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1000 | live | updates | 99.56 | 153.39 | 61.52–165.40 | 27.03 | 66.83 | 22.20–69.81 |
| 1000 | cached | updates | 8.85 | 35.66 | 7.31–56.93 | 6.74 | 8.02 | 6.43–9.13 |
| 1000 | live | namespace | 96.30 | 140.10 | 59.95–143.07 | 29.51 | 67.75 | 25.22–72.24 |
| 1000 | cached | namespace | 8.39 | 44.39 | 7.20–57.44 | 6.37 | 7.50 | 5.80–7.76 |
| 1000 | live | reset | 92.45 | 159.35 | 58.93–203.03 | 27.60 | 66.43 | 23.27–151.72 |
| 1000 | cached | reset | 9.00 | 29.53 | 6.84–39.72 | 7.32 | 10.42 | 6.07–13.67 |
| 1000 | live | delete | 95.16 | 152.00 | 60.14–181.83 | 28.50 | 51.34 | 23.65–108.25 |
| 1000 | cached | delete | 8.52 | 24.49 | 7.57–68.75 | 7.30 | 9.25 | 6.31–13.01 |
| 1000 | live | restore | 98.87 | 142.99 | 59.32–172.68 | 27.43 | 63.94 | 24.33–73.16 |
| 1000 | cached | restore | 10.41 | 15.19 | 7.63–46.37 | 27.77 | 61.04 | 23.89–79.70 |

### Separate allocation and call probes

| 1,000 buffers | Revision | Lua allocation (MiB) | Released (MiB) | Render closures | get | count | is_enabled |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| live | Pin | 49.09 | 3.23 | 1000 | 1 | 0 | 1000 |
| live | Local | 5.18 | 0.48 | 4 | 0 | 1001 | 1000 |
| cached | Pin | 3.63 | 3.23 | 1000 | 0 | 0 | 1000 |
| cached | Local | 1.46 | 0.48 | 4 | 0 | 0 | 1000 |
| off | Pin | 3.18 | 2.78 | 1000 | 0 | 0 | 0 |
| off | Local | 1.56 | 0.58 | 5 | 0 | 0 | 0 |

### Instrumented redraw phases

Each row uses a separate 25-frame pass after the normal samples and warm-up. Timings are inclusive. Collection includes diagnostic aggregation, and the final tabline includes section partitioning and clipping. Clipping includes assembly of the visible entries. The phase times overlap and cannot be added.

| Mode | Inclusive phase | Pin median | Pin p95 | Pin range | Local median | Local p95 | Local range |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| live | Diagnostics | 92.686 | 130.259 | 52.569–132.726 | 20.602 | 59.858 | 16.895–60.051 |
| live | Buffer collection | 98.151 | 135.278 | 57.472–137.559 | 25.110 | 65.865 | 20.833–68.320 |
| live | Grouping and sorting | 0.192 | 0.300 | 0.105–0.314 | 0.120 | 0.291 | 0.094–0.294 |
| live | Partition by active entry | 0.036 | 0.080 | 0.030–0.129 | 0.016 | 0.026 | 0.014–0.042 |
| live | Clip and assemble | 0.220 | 0.360 | 0.148–0.548 | 0.206 | 0.281 | 0.169–0.282 |
| live | Layout and serialization | 0.309 | 0.489 | 0.240–0.773 | 0.278 | 0.361 | 0.228–0.388 |
| cached | Diagnostics | 0.284 | 0.532 | 0.165–0.548 | 0.066 | 0.110 | 0.050–0.151 |
| cached | Buffer collection | 4.221 | 6.400 | 3.537–13.492 | 4.163 | 8.181 | 3.165–10.141 |
| cached | Grouping and sorting | 0.154 | 0.695 | 0.087–2.410 | 0.253 | 0.631 | 0.095–1.458 |
| cached | Partition by active entry | 0.044 | 0.085 | 0.033–0.128 | 0.019 | 0.054 | 0.012–0.088 |
| cached | Clip and assemble | 0.171 | 0.305 | 0.136–0.589 | 0.148 | 0.441 | 0.111–0.497 |
| cached | Layout and serialization | 0.265 | 0.427 | 0.213–0.899 | 0.218 | 0.605 | 0.150–0.626 |
