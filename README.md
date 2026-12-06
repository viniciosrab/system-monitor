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
- CPU, memory and GPU, each with two minutes of graph and details: threads and load; RAM and swap; GPU model, VRAM and temperature. CPU adds one bar per thread.
- The busiest apps, processes grouped by name (`chrome ×97`), with their CPU share and memory. Click **CPU** or **Memory** to sort by it.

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
