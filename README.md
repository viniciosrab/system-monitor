# system-monitor

Omarchy plugin that shows CPU, memory and GPU use on the bar, with a panel for a closer look.

## On the bar

Each reading has a label, a small graph of the last minute and its percentage:

- **CPU**: share of time the processors were busy, from `/proc/stat`.
- **RAM**: memory in use (total minus available), from `/proc/meminfo`.
- **GPU**: load of the first NVIDIA card (through `nvidia-smi`) or the first AMD card (through `amdgpu` sysfs). With neither, the GPU reading is hidden.

Readings update every two seconds and take the theme's warning color from 75% and its urgent color from 90%.

Right-click the readings to switch to the next style, in this order:

| Style | Looks like |
|---|---|
| Graph (default) | label, a graph of the last minute and the percentage as small as the label |
| Compact | label and percentage |
| Icons | icon and percentage |
| Bars | label, a thin fill bar, percentage |
| Mini bars | Bars, tighter, with the percentage as small as the label |
| Divided | Mini bars with a thin upright line between readings |
| Dashed | Mini bars with a short dash between readings |
| Rings | label, a small ring gauge and the percentage as small as the label, with a thin upright line between readings |
| Minimal | three thin vertical bars, nothing else |

The choice is saved as the widget's `style` in `~/.config/omarchy/shell.json`, so it can also be set from the terminal: `omarchy bar set vinicios.system-monitor style rings`.

## The panel

Left-click any reading to open it:

- Uptime.
- A line under the title saying what is happening, or just happened: what is busy now (`CPU busy (87%)`), else a CPU or GPU at 80 °C or more, a download from 1 MiB/s, a CPU or GPU peak from 75% in the last 30 seconds (`CPU peaked at 90%, 10 s ago`), or `All calm`.
- CPU, memory, GPU and network as four tiles in a 2×2 grid, each with its reading large, its temperature (CPU, GPU) or upload speed (network) in the corner, and two minutes of graph with the peak marked and written under it (`peak 90% · 14 s ago`); memory shows how much is in use instead. A tile past its limit (75%, 80 °C, or a download from 1 MiB/s) turns over to the foreground color and names why (`busy`, `hot`, `downloading`); calm tiles stay quiet. Without a GPU, the network tile takes its place.
- Network speed counts the physical interfaces only (loopback, Docker, VM and VPN links left out, since their traffic also crosses a physical one): download large and filled in the graph, upload as a line, on one scale.
- Disk space, one line and bar per disk: the filesystems on a device, each shown once at its shortest mount point (btrfs subvolumes of one disk count once), from `df` every thirty seconds and when the panel opens. Boot and EFI partitions are left out.
- The busiest apps, processes grouped by app (`chrome ×97`), with their CPU share, memory and, with an NVIDIA card, GPU share (from `nvidia-smi pmon`; Chromium and Electron apps draw through their GPU process, which counts toward the app). Click **CPU**, **Memory** or **GPU** to sort by it. Apps are named from their command line, not the kernel's 15-character process name: `chrome-headless-shell` instead of `chrome-headless`, `node` instead of `node-MainThread`, a script run by Python, Node or a shell under its own name (or its npm package's), and a Flatpak app under the name its launcher shows (`Figma Linux Next`, `ZapZap`) instead of `electron` or `QtWebEngineProcess`.

The process list is refreshed in the background every ten seconds, so it is there the moment the panel opens, and every two seconds while it is open. To open it from a keybinding:

```sh
omarchy-shell shell toggle vinicios.system-monitor
```

## Install

```sh
omarchy plugin add https://github.com/viniciosrab/system-monitor.git --enable
omarchy bar put vinicios.system-monitor --section right
```

The plugin samples once for all bars, while it is enabled. `omarchy plugin disable vinicios.system-monitor` stops it, `nvidia-smi` included.

## Develop

```sh
node --test tests/                                   # unit tests for Model.js
omarchy plugin validate .
omarchy agent look plugin . --set cpu=12 --set memory=78 --set gpu=93
```

The parsing rules live in `Model.js` (pure, tested under node); `Service.qml` reads the files and runs `nvidia-smi`; `BarWidget.qml`, `Readings.qml`, `Meter.qml`, `Sparkline.qml` and `Ring.qml` draw the bar; `Panel.qml` is the panel. A plugin linked from outside `~/.config/omarchy/plugins` picks up QML changes only after `omarchy restart shell`.
