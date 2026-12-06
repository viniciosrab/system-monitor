# system-monitor

Omarchy plugin that shows CPU, memory and GPU use on the bar.

- **CPU**: share of time the processors were busy, from `/proc/stat`.
- **Memory**: RAM in use (total minus available), from `/proc/meminfo`.
- **GPU**: load of the first NVIDIA card (through `nvidia-smi`) or the first AMD card (through `amdgpu` sysfs). With neither, the GPU reading is hidden.

Readings update every two seconds and turn the bar's urgent color at 90% or more. Hover a reading for details (memory in GiB, VRAM, GPU temperature); click it to open btop.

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
omarchy agent look plugin . --set cpu=12 --set memory=45 --set gpu=93
```

The parsing rules live in `Model.js` (pure, tested under node); `Service.qml` reads the files and runs `nvidia-smi`; `BarWidget.qml` and `Meter.qml` draw the readings.
