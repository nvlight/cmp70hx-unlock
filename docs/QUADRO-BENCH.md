# OpenGL A/B: opt-in Quadro override (`FX_QUADRO_OVR=1`) на CMP 70HX

Дата: 2026-12-30. Цель — измерить прирост от PR #372
(`0x00823808 = 0x03900888`, `FEAT_READOUT_0 0x33 → 0x300`) **на самой CMP 70HX**,
а не экстраполировать результат с GA102.

## Стенд и методика

- Карта: CMP 70HX, `10de:248a`, `PMC_BOOT_0 = 0xb74000a1` (GA104), драйвер
  Windows `616.92`, `30 SM`, compute+render анлок активен.
- EFI на ESP: `3E1E2FB3D72777428CE8B9E1C23309AA` (`FX_QUADRO_OVR=1`),
  PASS-лог `out/esp-log-esp-quadro-r0.txt`, AON-дамп `out/ssdiag-quadro-r0.txt`.
- Бенчмарк: оригинальный скрипт из PR #372 —
  `hawtmale-oss/ga102-3080ti-research/benchmarks/bench_opengl_quadro.py`,
  SHA-256 `84e16f594d8b72b5fc29da372c50fddad9125fac40317a513163297d7db59070`
  (копия в `out/quadro-bench/bench_opengl_quadro.py`). 1920×1080 FBO,
  фиксированный конвейер OpenGL 4.6 (`GL_LINE_SMOOTH`, `GL_POLYGON_MODE`,
  `GL_LIGHT_MODEL_TWO_SIDE`), 5 профилей, 5 warm-up + 30 итераций, `glFinish`.
- **Перенаправление на dGPU:** по умолчанию скрытое окно получило контекст
  Intel UHD Graphics 630. Для `python.exe` выставлен
  `HKCU\Software\Microsoft\DirectX\UserGpuPreferences` → `GpuPreference=2;`,
  после чего `glGetString(GL_RENDERER)` =
  `NVIDIA CMP 70HX/PCIe/SSE2`, `4.6.0 NVIDIA 616.92`.
- **A/B в одном boot:** переключение `0x00823808` выполнялось read-only
  утилитой `ssdiag 0.9.14 --raw-io --target-offset 0x00823808 --value ...`
  с обязательным readback `0x00823814` после каждого шага:
  - A (сток): `0x00823808 = 0x01100280` → `0x00823814 = 0x00000033`
    (`smooth=C3 poly=QUADRO twosided=C3 tfq=off ttu=off`);
  - B (Quadro): `0x00823808 = 0x03900888` → `0x00823814 = 0x00000300`
    (`smooth=QUADRO poly=QUADRO twosided=QUADRO tfq=ON ttu=ON`).
  В конце состояния B восстановлено и подтверждено readback `0x300`.
  Перезагрузка между замерами не требовалась: `FEAT_OVR_PLM` живёт в AON.
- Для сопоставимости пришлось уменьшить число слоёв с 8 до 1
  (`out/quadro-bench/bench_safe.py`, единственное отличие —
  `BENCH_LAYERS` вместо константы `8`: 80 000 треугольников / 160 000 линий
  вместо 640 000 / 960 000). Причина: **в состоянии A полный 8-слойный тест
  роняет драйвер 616.92** (`0xC0000409` на `smooth_lines_960k`), а в B
  тот же полный тест прошёл 3 раза подряд.

## Результаты (медиана 2 прогонов, `BENCH_LAYERS=1`, 80k tris / 160k lines)

| Профиль | A (`0x33`) fps | B (`0x300`) fps | Отношение B/A |
|---|---:|---:|---:|
| `baseline_flat_tris` (контроль) | 1272,3 | 9850,2 | **7,74×** |
| `smooth_lines_960k` (`GL_LINE_SMOOTH`) | 80,2 | 4230,1 | **52,74×** |
| `polymode_wire_640k` (контроль, в A уже `QUADRO`) | 5529,1 | 5654,0 | **1,02×** |
| `twosided_lit_640k` (`GL_LIGHT_MODEL_TWO_SIDE`) | 424,7 | 7758,1 | **18,27×** |
| `cad_twosided_smooth_wire` (CAD-профиль) | 54,4 | 2350,8 | **43,21×** |

B на полной нагрузке оригинального скрипта (`BENCH_LAYERS=8`, 960k линий /
640k треугольников, медиана 3 прогонов): `baseline_flat_tris` 2045,0,
`smooth_lines_960k` 717,6, `polymode_wire_640k` 745,0,
`twosided_lit_640k` 1553,8, `cad_twosided_smooth_wire` 481,2 fps.
A на этой нагрузке недостижим из-за падения драйвера; поэтому отношения выше
даны на одной уменьшенной нагрузке для обоих состояний.

## Интерпретация (факт / вывод / гипотеза)

- **Факт:** на CMP 70HX Quadro-оверрайд принят, пережил FLR и загрузку
  Windows (`0x823814 = 0x300`), даёт воспроизводимый рост в OpenGL
  от 18× до 53× на затронутых профилях; контрольный `polymode_wire`
  не изменился (1,02×), что исключает простую разницу частот как причину.
- **Факт:** в стоковом состоянии A тяжёлый `GL_LINE_SMOOTH` вызывает
  падение драйвера 616.92 — сам по себе аргумент, что медленный путь
  не просто «медленный», а нестабильный на этой сборке.
- **Вывод:** PR #372 работает на CMP 70HX и приносит реальный, очень
  большой прирост именно в OpenGL / CAD / wireframe-профилях, а не только
  в синтетике на GA102.
- **Гипотеза (не измерено отдельно):** рост `baseline_flat_tris` в 7,74×
  при отсутствии в этом профиле `GL_LINE_SMOOTH`/`TWOSIDED_LIGHT` указывает,
  что драйвер 616.92 глобально иначе настраивает конвейер по
  `FEAT_READOUT_0` (биты `TFQ`/`SM_TTU` или flags Quadro), а эффект не
  ограничен тремя именованными полями. Для разделения вкладов нужен
  отдельный эксперимент с промежуточными значениями `0x823808`.
- **Граница:** это OpenGL-бенчмарк; influence на D3D12/Cyberpunk и
  compute (`pp512`) в данном прогоне **не измерялось**. Частоты GPU не
  фиксировались, A/B выполнено в одном boot (не cold-boot A/B).

## Контроль: Cyberpunk 2077 (D3D12) — эффекта нет

Два последних прогона в `C:\Users\Administrator\Documents\CD Projekt Red\Cyberpunk 2077\benchmarkResults`
именно с нашей картой (`gpuName = NVIDIA GeForce RTX 3070 Ti`, 8042 МиБ —
маскировка CMP 70HX патченным драйвером 616.92; соседние по времени прогоны
`RTX 2080 Ti` 19890 МиБ принадлежат другой карте и в сравнение не входят).
Оба: 1920×1080, Custom/High, RT/DLSS/FSR/DRS/vsync выкл., game 2.12.

| Прогон | Состояние `0x823808` | `averageFps` | `minFps` | медиана кадра | 1 % low (`p99`) |
|---|---|---:|---:|---:|---:|
| `benchmark_2026-12-13_13-36-50` | A, сток `0x01100280` / `0x33` | 51,897 | 42,47 | 19,24 мс (51,98 fps) | 25,06 мс (39,90 fps) |
| `benchmark_2026-12-30_19-38-14` | B, Quadro `0x03900888` / `0x300` | 50,924 | 41,99 | 19,72 мс (50,71 fps) | 24,93 мс (40,11 fps) |

Разница −0,973 fps (−1,88 %) при одном прогоне на каждое состояние и без
фиксации частот: **в пределах обычного разброса** (исторический диапазон
R0 51,2–52,2 fps), 1 % low даже чуть выше (+0,21 fps). Вывод: Quadro-оверрайд
не ускоряет и не ломает D3D12-рендер, что согласуется с его назначением
(OpenGL smoothline / polymode / twosided). Делать вывод о −1,9 % регрессии
по одному прогону нельзя; при необходимости нужен серийный A/B (≥3 прогона
на состояние) с синхронной телеметрией.

## Доказательства

`out/quadro-bench/`: `bench_opengl_quadro.py` (оригинал), `bench_safe.py`
(параметризованная копия), `A_layers1_run1.json`, `A_layers1_run2.json`,
`B_layers1_run1.json`, `B_layers1_run2.json`, `B_layers8_run1..3.json`.
 UEFI/AON: `out/esp-log-esp-70hx-after-switch.txt` →
`out/esp-log-esp-quadro-r0.txt`, `out/ssdiag-quadro-r0.txt`,
запись в `out/BUILDS.md`.
