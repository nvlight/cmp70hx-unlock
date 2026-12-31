# Игровые измерения

Канонический результат проекта — Cyberpunk 2077, 50 fps / 135 Вт при
`GFX_SPEED_SELECT=0x4`. Сравнивать прогоны можно только при одинаковых сцене,
разрешении, preset, RT, DLSS, версии игры и драйвере.

Игра сохраняет эти условия в `summary.json`; используйте:

```powershell
out\bench-game.ps1
out\bench-game.ps1 -Card '3070 Ti' -All
out\bench-game.ps1 -Card '3070 Ti' -NoRT -NoDLSS
```

По умолчанию скрипт фильтрует также объём RAM, потому что в каталоге могут быть
результаты нескольких машин с одинаковым spoofed GPU name. `-ShowDropped`
объясняет фильтрацию, `-AnyMachine` отключает её.

`summary.json` не содержит мощность и частоты; их записывают отдельным NVML/
HWiNFO замером во время того же прогона. Не объединяйте несинхронные источники.
Число кадров различается с FPS, потому что benchmark идёт по времени; отсутствие
`summary.json`/`frames.csv`, а не малое число кадров, указывает на обрыв.

## Stage 1, 2026-12-13

На драйвере 616.92 в каталоге сохранено 28 текущих прогонов
Cyberpunk 2077 `1920×1080`, texture `High`, RT off, DLSS off, FG off:
медиана average FPS `51.929`, 25 из 28 в диапазоне `51.6–52.2`, три
старых/холодных выброса (`8.858`, `16.300`, `8.882`). Это D3D12 raster
workload, но не DXR: RT-прогоны на текущем драйвере не повторялись.
Машинная сводка и группировка по драйверу/RT/DLSS:
[`../out/stage1/cyberpunk-cmp70hx.json`](../out/stage1/cyberpunk-cmp70hx.json).
Полный контекст: [`STAGE1-30SM-AUDIT.md`](STAGE1-30SM-AUDIT.md).

Полная методика и таблица исходных прогонов:
[`history/GAME-BENCH-LOG.md`](history/GAME-BENCH-LOG.md).

## RT-верификация, 2026-12-31

RT Medium (rayTracingEnabled=true, reflections=true, sun/local shadows
on, lighting Medium, path tracing off), 1920×1080, DLSS off, драйвер
616.92, игра 2.12, запуск `Cyberpunk2077.exe -benchmark` (автоматический
прогон, три повтора, медиана = каждый прогон):

| Прогон | Папка | avg fps | min | max |
|---|---|---|---|---|
| 1 | `benchmark_2026-12-31_07-58-17` | 8,75 | 7,07 | 13,70 |
| 2 | `benchmark_2026-12-31_08-01-10` | 8,76 | 7,14 | 13,67 |
| 3 | `benchmark_2026-12-31_08-04-01` | 8,75 | 7,01 | 13,61 |

RT Medium исполняется на текущем драйвере без крашей — пробел Stage 1
(«DXR tier 1.0 заявлен, workload-доказательства нет») закрыт именно для
DXR 1.0-пути.

**Важная граница (измерено 2026-12-31):** это НЕ доказывает работу аппаратных
RT-ядер (TTU). После живого Quadro override (`0x823808=0x03900888`,
`0x823814=0x300`) карта по-прежнему сообщает `d3d12_raytracing_tier=10`
(DXR 1.0, RGS/TraceRay с программным fallback), `VK_KHR_ray_query`
отсутствует, а GA10x-поле `OPT_SM_TTU_EN (0x00820168)` читается `0`; запись
`0x820168 ← 1` отброшена. Подробности и источники:
[`FULL-UNLOCK-RESEARCH-2026-12-31.md`](FULL-UNLOCK-RESEARCH-2026-12-31.md)
§3.3, сырые выводы — `out/research-2026-12-31/`. Настройки игры после
прогонов возвращены из бэкапа (`UserSettings-before-RT-20261231.json`).
