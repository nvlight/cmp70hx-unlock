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
