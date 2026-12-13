# Render/capability evidence: `render-probe-v1`

`src/tools/render-probe.py` собирает уже полученные измерения в один
машиночитаемый отчёт. Он не меняет GPU и не запускает UEFI-записи. Формат
предназначен для R0/экспериментальных A/B-прогонов на CMP 70HX `10de:248a`.

## Контракт

Входной JSON обязан содержать:

- `target` с `vendorId=0x10DE`, `deviceId=0x248A`;
- `build` с `commit`, `compiler`, `loaderMd5`, `loaderSize` и `driver` с
  `os`, `version`;
- непустые `topology`, `rmInfo`, `classes`, `apiResults` с сырыми значениями и
  их расшифровкой;
- `workloads`: не менее трёх прогонов каждой конфигурации, одинаковый
  `settingsId`, FPS, frame time и telemetry;
- `capabilities`: отдельные записи `dxr`, `vulkanRayTracing`, `optix`,
  `tensor`, `nvenc`, `nvdec` и `nvjpg`;
- raster workloads для D3D11, D3D12 и Vulkan (поле `api`); нерендерные режимы
  помечаются отдельным `kind` и не удовлетворяют этому требованию.
- `acceptance`: `distinctSmidCount`, `shaderGainPercent`, `xidCount`, `code43`,
  `memoryErrorCount`, `uefiLogVerified`.

Обязательные telemetry-поля каждого прогона: graphics/compute/memory
utilization, SM/memory clocks, P-state, power, throttle reasons. Данные кадров
берутся из PresentMon либо нативного отчёта теста; источник указывается в raw
manifest и не подменяется вычисленным выводом.

Каждая capability проходит четыре независимых стадии:

1. `declared` — драйвер/API заявляет функцию;
2. `contextCreated` — контекст действительно создан;
3. `workloadCompleted` — задача завершилась без fallback;
4. `hardwareThroughputConfirmed` — измерен аппаратный throughput.

У каждой стадии есть `status` (`pass`, `fail`, `not-run`) и непустое
`evidence`. Поздняя стадия не может быть `pass`, если ранняя не прошла.
Поэтому строка Vulkan extension, RM count или успешная инициализация OptiX
сами по себе никогда не дают итоговый PASS.

`complete` означает, что отчёт доказательно завершён; отрицательная стадия со
статусом `fail` тоже может быть полным результатом. `fullyUnlocked` — отдельный
и более строгий итог: все capability должны пройти, наблюдаться не менее 48
различных `%smid`, shader-bound прирост должен быть не менее 40%, а Xid,
Code 43 и memory errors — отсутствовать; свежий UEFI-лог должен пройти
`verify-log.ps1`. Поэтому полный R0-отчёт на 30 SM корректно будет иметь
`complete=true`, `fullyUnlocked=false`.

Для A/B-конфигурации задаётся `compareTo`. Эффект считается повторяемым при
модуле изменения медианного FPS не менее 5% и расхождении медианной SM-частоты
не более 2%. Итог содержит сами медианы, диапазон FPS и обе дельты.

## Запуск

```bash
python3 src/tools/render-probe.py --input probe-input.json \
  --output render-probe-r0.json
python3 src/tools/render-probe.py --check render-probe-r0.json
```

Код `0` при сборке означает полный набор доказательств (в том числе завершённый
отрицательный результат); `2` — незавершённый отчёт. Статус полной
разблокировки читается только из `verdict.fullyUnlocked`. Ошибка контракта
завершается сообщением `ERROR` и ненулевым кодом. В git следует добавлять
только осознанно отобранные JSON-доказательства без firmware/ROM/бинарников.

Инструмент не объявляет 48 SM по одному RM-числу. Для такого результата всё
равно нужны 48 различных `%smid`, ненулевые per-SM counters, отсутствие Xid и
ошибок памяти и не менее 40% прироста shader-bound workload при одинаковой
частоте.
