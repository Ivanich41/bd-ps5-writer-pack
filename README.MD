# Создание Blu-ray с фильмами для PlayStation 5
Пример работы цепочки на выходе
![example](./example.png)

## 1. Необходимое программное обеспечение

| Программа | Назначение | macOS |
|---|---|---|
| FFmpeg и FFprobe | Конвертация и анализ потоков | Есть [сборки для macOS](https://ffmpeg.org/download.html#build-mac). |
| Скрипт подготовки Blu-ray | Автоматическая подготовка фильмов | `Prepare-BluRay.sh` запускается через Bash и использует `ffmpeg`, `ffprobe` и `jq`. |
| OpenBDAuth | Сборка Blu-ray с меню и запись ISO | Официальная сборка для Apple Silicon (M1 и новее) с macOS 13+. [Требования OpenBDAuth](https://github.com/ZClassified/OpenBDAuth#platforms) |
| tsMuxeR | Сборка Blu-ray без меню, диагностика | Есть [сборки для macOS](https://justdan96.github.io/tsMuxer/docs/INSTALLATION.html#macos). |
| ImgBurn | Запись ISO на диск | Windows. На Mac используйте вкладку Burn в OpenBDAuth. [ImgBurn](https://www.imgburn.com/) |
| VLC | Проверка воспроизведения | Есть [сборки для Apple Silicon и Intel](https://download.videolan.org/vlc/last/macosx/). |
| MPC-HC | Проверка воспроизведения | Windows. На Mac используйте VLC. [Требования MPC-HC](https://github.com/clsid2/mpc-hc#system-requirements) |

### Ссылки

- FFmpeg: https://ffmpeg.org/download.html
- OpenBDAuth: https://github.com/ZClassified/OpenBDAuth/releases
- tsMuxeR: https://github.com/justdan96/tsMuxer/releases
- ImgBurn: https://www.imgburn.com/
- VLC: https://www.videolan.org/vlc/

## 2. Структура рабочих папок

```text
Корень репозитория
├── Prepare-BluRay.ps1
├── Prepare-BluRay.sh
├── Movies\
├── Prepared\
└── Output\
```

- Movies — рабочая папка для исходных видео на время подготовки диска.
- Prepared — извлечённые и подготовленные потоки.
- Output — готовые ISO-образы.

Команды `-Clean` на Windows и `--clean` на macOS очищают папку `Movies` после подтверждения.

## 3. Краткий рабочий процесс

```text
MKV / AVI / MP4 -> Prepare-BluRay.ps1 (Windows)
MKV             -> Prepare-BluRay.sh (macOS)
  -> H.264 + LPCM + SRT/SUP
  -> OpenBDAuth
  -> ISO UDF 2.50
  -> ImgBurn (Windows) или OpenBDAuth Burn (macOS)
  -> BD-R
  -> PS5
```

## 4. Подготовка фильмов на Windows

После клонирования откройте PowerShell в корне репозитория, где лежит `Prepare-BluRay.ps1`. Поместите файлы MKV, AVI или MP4 в папку `Movies`. Для подготовки фильмов команды `ffmpeg` и `ffprobe` должны быть доступны через `PATH`.

Пути по умолчанию считаются от папки скрипта, поэтому его можно вызвать по полному пути из другого каталога. Примеры запуска ниже рассчитаны на запуск из корня репозитория.

### Рекомендуемый режим для двух фильмов на BD-25

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -AudioLanguage rus -Channels 2
```

Результат:

- H.264 без перекодирования, если параметры подходят.
- Исправление заголовков SEI/AUD.
- Русские аудиодорожки LPCM.
- Стерео 2.0, 16 бит, 48 кГц
  для многоканальных исходников.
- Извлечение поддерживаемых субтитров.
- Добавление чёрных полос при необходимости.

## 5. Ключи PowerShell-скрипта

| Ключ | По умолчанию | Назначение |
|---|---|---|
| -Source | `Movies` рядом со скриптом | Папка исходников |
| -Output | `Prepared` рядом со скриптом | Папка результатов |
| -Channels | 2 | Максимум каналов: 2 или 6 |
| -AudioLanguage | all | all / rus / eng |
| -VideoQuality | 19 | CQ для NVENC, CRF для CPU |
| -VideoBitrate | 8 | Целевой битрейт NVENC, Мбит/с |
| -KeepSEI | false | Сохранить исходные SEI |
| -ForceCPU | false | Отключить NVENC |
| -Clean | false | Очистить `Movies`, `Prepared` и `Output` после подтверждения |

### Очистка рабочих папок

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -Clean
```

Скрипт покажет полные пути файлов и вложенных папок в `Movies`, `Prepared` и `Output` рядом со скриптом. В список попадут исходные видео, подготовленные потоки и готовые ISO. Чтобы удалить перечисленное без корзины, введите `YES`. Для отмены нажмите Enter.

Сами рабочие папки и файлы `.gitkeep` в их корне сохраняются. Для очистки FFmpeg не нужен. Параметры `-Source` и `-Output` не добавляют папки в список очистки.

### Примеры запуска

Все озвучки, стерео:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -Channels 2
```

Русская озвучка, до 5.1:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -AudioLanguage rus -Channels 6
```

Все озвучки, до 5.1:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -Channels 6
```

Экономия места при перекодировании:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -AudioLanguage rus -Channels 2 -VideoQuality 21 -VideoBitrate 6
```

Кодирование процессором:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -ForceCPU
```

Сохранение SEI:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Prepare-BluRay.ps1" -KeepSEI
```

## 6. Обработка видео

| Исходник | Действие |
|---|---|
| H.264 1920x1080 | Копирование* |
| H.264 1280x720 | Копирование* |
| H.264 1920x800 | Чёрные полосы до 1920x1080 |
| H.264 1280x534 | Чёрные полосы до 1280x720 |
| H.265 / HEVC | Конвертация в H.264 |
| AV1 | Конвертация в H.264 |
| 4K SDR | Уменьшение до Full HD |
| HDR | Остановка с предупреждением |

* При подходящем формате пикселей и пропорциях.

При необходимости перекодирования используется NVIDIA NVENC.
При ошибке NVENC используется libx264 на CPU.

Частота кадров сохраняется исходная.
Полное соответствие стандарту Blu-ray не гарантируется.

### Качество перекодирования

| VideoQuality | Качество |
|---|---|
| 16 | Очень высокое |
| 18 | Высокое |
| 19 | Рекомендуемое |
| 21 | Экономия места |
| 23 | Умеренное |

Размер результата зависит от содержимого видео.
VideoBitrate не гарантирует точный размер файла.

## 7. Обработка аудио

Используется LPCM вместо AC3.

Параметры:

- PCM 16 bit.
- 48000 Hz.
- До 2 или 6 каналов.
- WAV или W64.
- Коррекция временных меток через aresample.

Язык определяется по метаданным аудиодорожки.

Если язык не указан, дорожка получает обозначение und.
Если метаданные неверные, использовать AudioLanguage all.

### Размер аудио для двухчасового фильма

| Формат | Размер |
|---|---:|
| LPCM Stereo | 1,38 GB |
| LPCM Stereo RU + EN | 2,76 GB |
| LPCM 5.1 | 4,15 GB |
| LPCM 5.1 RU + EN | 8,29 GB |

Для двух фильмов на BD-25 предпочтительно:
одна русская дорожка LPCM 2.0 на фильм.

## 8. Результат работы скрипта

```text
Prepared\
└── Movie\
    ├── video.264
    ├── audio_01_rus_2ch.wav
    ├── audio_02_eng_2ch.wav
    ├── sub_01_rus_forced.srt
    ├── sub_02_rus.srt
    ├── sub_03_eng.srt
    └── metadata.json
```

Количество файлов зависит от потоков в исходном видео и параметров запуска.

Для AVI и MP4 Windows-скрипт сохраняет расширение в имени папки, например `Prepared\Movie.avi` и `Prepared\Movie.mp4`. Для `Movie.mkv` папка называется `Prepared\Movie`.

Форматы субтитров:

- SRT — текстовые.
- SUP — графические PGS.
- ASS/SSA — преобразуются в SRT с потерей оформления.

Неподдерживаемые форматы пропускаются с предупреждением.

## 9. Сборка диска в OpenBDAuth

1. Запустить OpenBDAuth.
2. Перейти во вкладку Disc, минуя Prepare.
3. Создать Main menu.
4. Создать отдельный блок Film для каждого фильма.
5. Добавить video.264 в каждый Film.
6. Добавить необходимые WAV/W64-дорожки.
7. Добавить SRT/SUP.
8. Указать языки дорожек.
9. Настроить Audio At start.
10. Настроить Subtitles At start.
11. Добавить фон меню с обложками.
12. Создать кнопки выбора фильмов.
13. Соединить блоки навигации.
14. Проверить через Simulate disc.
15. Нажать Build Disc.
16. Выбрать ISO Image.
17. Указать папку `Output` в корне репозитория.
18. Нажать Start Export.

### Навигация

Disc start
    |
Main menu
    |-- Film 1
    |-- Film 2

После окончания фильма — возврат в Main menu.

### Оформление меню

- Фоновое изображение: 1920x1080.
- Обложки фильмов на общем фоне.
- Кнопки Text — для отображения названий.
- Кнопки Highlight — только подсветка.
- Проверить соответствие каждой кнопки своему фильму.

## 10. Проверка ISO

1. Смонтировать ISO в операционной системе.
2. Открыть BDMV\STREAM.
3. Найти большие файлы M2TS.
4. Проверить каждый фильм через VLC. На Windows также можно использовать MPC-HC.
5. Проверить звук и переключение дорожек.
6. Проверить субтитры.
7. Проверить синхронизацию в начале, середине и конце.
8. Проверить размер ISO.

Для BD-25 желательно иметь 22–23 GB
подготовленных потоков или меньше.

Окончательный размер определяется после сборки ISO.

## 11. Запись Blu-ray

### Windows через ImgBurn

1. Вставить чистый BD-R.
2. Запустить ImgBurn.
3. Выбрать Write image file to disc.
4. Указать готовый ISO.
5. Выбрать привод Blu-ray, в который вставлен диск.
6. Выбрать скорость записи, которую поддерживают привод и диск.
7. Verify — включить.
8. Test Mode — выключить.
9. Начать запись.

Файловая система UDF 2.50 уже находится внутри ISO.
Дополнительно настраивать её не нужно.

Если привод открыл лоток перед Verify,
вставить диск обратно и закрыть лоток.

Дождаться Operation Successfully Completed.

### macOS через OpenBDAuth

Откройте вкладку **Burn** в OpenBDAuth 1.32 или новее. Выберите готовый ISO и привод Blu-ray, включите **Verify disc after burning** и запустите запись. [Документация OpenBDAuth](https://github.com/ZClassified/OpenBDAuth#three-workspaces)

## 12. Проверка на PS5

- Запуск диска.
- Главное меню.
- Выбор каждого фильма.
- Воспроизведение видео.
- Наличие звука.
- Переключение озвучек.
- Субтитры.
- Перемотка.
- Синхронизация звука.
- Возврат в главное меню.

## 13. Альтернативная сборка через tsMuxeR

Используется для одного фильма или диагностики.

1. Запустить tsMuxerGUI.
2. Добавить video.264.
3. Добавить LPCM WAV/W64.
4. Добавить SRT/SUP.
5. Указать языки.
6. Выбрать Blu-ray ISO.
7. Нажать Start muxing.
8. Проверить ISO.
9. Записать через ImgBurn на Windows или через вкладку Burn в OpenBDAuth на macOS.

tsMuxeR не создаёт полноценное интерактивное меню.

Для двух независимых фильмов использовать OpenBDAuth.

## 14. Типовые ошибки

| Ошибка | Решение |
|---|---|
| MKV need track parameter | Извлечь video.264 отдельно |
| На PS5 нет звука | Проверить формат дорожки. Для AC3 пересобрать диск с LPCM |
| WAV invalid filesize | Использовать Wave64 |
| Non-monotonic DTS | aresample async, проверить синхронизацию |
| Not enough buffer for write headers | Исправить SEI/AUD |
| Non-standard resolution | Добавить чёрные полосы |
| ISO слишком большой | Оставить необходимые озвучки, использовать 2.0 |
| Нет подписей кнопок | Переключить Highlight на Text |
| NVENC failed | Использовать CPU или обновить FFmpeg/драйвер |
| HDR detected | Требуется отдельное преобразование HDR в SDR |

## 15. Диагностические команды

В примерах ниже замените `Movie` на имя своего фильма.

### Проверка исходного MKV

```powershell
ffprobe -hide_banner ".\Movies\Movie.mkv"
```

### Определение языков озвучки

```powershell
ffprobe -v error -select_streams a -show_entries stream=index,codec_name,channels:stream_tags=language,title -of json ".\Movies\Movie.mkv"
```

### Проверка звука готового Blu-ray

```powershell
$stream = Read-Host "Введите полный путь к файлу M2TS из BDMV\STREAM на смонтированном диске"
ffprobe -v error -select_streams a -show_entries stream=index,codec_name,channels,sample_rate,bit_rate "$stream"
```

Ожидаемый результат LPCM Stereo:

codec_name=pcm_bluray
sample_rate=48000
channels=2
bit_rate=1536000

Ожидаемый результат LPCM 5.1:

codec_name=pcm_bluray
sample_rate=48000
channels=6
bit_rate=4608000

### Исправление заголовков H.264 без перекодирования

```powershell
ffmpeg -i ".\Prepared\Movie\video.264" -map 0:v:0 -c:v copy -bsf:v "filter_units=remove_types=6,h264_metadata=aud=insert" -f h264 ".\Prepared\Movie\video_fixed.264"
```

Удаление SEI может удалить Closed Captions
и другие встроенные метаданные.

### Проверка NVENC

```powershell
ffmpeg -hide_banner -encoders | Select-String "nvenc"
```

### Проверка разрешения видео

```powershell
ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,width,height,avg_frame_rate,pix_fmt ".\Prepared\Movie\video.264"
```

## 16. Ограничения

- HDR в SDR автоматически не преобразуется.
- Частота кадров автоматически не исправляется.
- Совместимость всех H.264-потоков не гарантируется.
- Исходные задержки дорожек могут требовать коррекции.
- Главы сохраняются в metadata.json,
  но автоматически в OpenBDAuth не импортируются.
- Перед повторной обработкой желательно очистить
  соответствующую папку фильма в Prepared.
- Для экспериментов желательно использовать BD-RE.
- Успешная проверка ISO на ПК не гарантирует
  воспроизведения на PS5.

## 17. Подготовка и запись на macOS

Для сборки с меню и записи нужен Mac с Apple Silicon, macOS 13 или новее и пишущий Blu-ray-привод. Установите OpenBDAuth 1.32 или новее и VLC. Для сборки без меню можно использовать tsMuxeR. [OpenBDAuth](https://github.com/ZClassified/OpenBDAuth/releases) · [VLC](https://download.videolan.org/vlc/last/macosx/) · [tsMuxeR](https://justdan96.github.io/tsMuxer/docs/INSTALLATION.html#macos)

### Подготовить потоки

1. Откройте «Терминал» в корне клонированного репозитория и положите исходные MKV в `Movies`.
2. Если установлен Homebrew, выполните `brew install ffmpeg jq`. Пакет FFmpeg включает `ffprobe` и `libx264`. На старых версиях macOS установите совместимые сборки и проверьте, что `ffmpeg`, `ffprobe` и `jq` доступны в `PATH`. [FFmpeg в Homebrew](https://formulae.brew.sh/formula/ffmpeg) · [jq в Homebrew](https://formulae.brew.sh/formula/jq)
3. Для двух фильмов на BD-25 запустите подготовку с русской дорожкой и максимум двумя каналами.

```bash
bash ./Prepare-BluRay.sh --audio-language rus --channels 2
```

Для каждого фильма скрипт сохраняет в `Prepared` видео H.264, PCM-дорожки в WAV или Wave64, поддерживаемые субтитры и `metadata.json`. Совместимый H.264 копируется. Для перекодирования используется `libx264` на процессоре.

| Ключ Bash-скрипта | По умолчанию | Назначение |
|---|---|---|
| `--source DIR` | `Movies` рядом со скриптом | Папка исходных MKV |
| `--output DIR` | `Prepared` рядом со скриптом | Папка подготовленных потоков |
| `--audio-language all\|rus\|eng` | `all` | Язык аудио по метаданным MKV |
| `--channels 2\|6` | `2` | Максимум аудиоканалов |
| `--video-quality CRF` | `19` | Качество при перекодировании через libx264 |
| `--keep-sei` | выключено | Сохранить SEI при копировании H.264 |
| `--help` | — | Показать справку |

Чтобы оставить все доступные озвучки и сохранить до 5.1, запустите `bash ./Prepare-BluRay.sh --channels 6`. Для другой папки укажите `--source "/путь/к/фильмам"` или `--output "/путь/к/результатам"`.

### Собрать, проверить и записать диск

1. В OpenBDAuth откройте **Disc**. Создайте главное меню и отдельный блок **Film** для каждого фильма. Добавьте видео, звуковые дорожки и субтитры из `Prepared`, настройте кнопки и проверьте их через **Simulate disc**.
2. Через **Build Disc → ISO Image** сохраните образ в `Output`. Смонтируйте ISO и откройте в VLC файлы M2TS из `BDMV/STREAM`. Проверьте звук, субтитры и синхронизацию.
3. Вставьте BD-R или BD-RE. Откройте **Burn** в OpenBDAuth, выберите ISO и привод. Включите **Verify disc after burning** и запустите запись.
4. Вставьте диск в PS5 и проверьте меню, запуск каждого фильма и переключение дорожек.

### Очистить рабочие папки

```bash
bash ./Prepare-BluRay.sh --clean
```

Проверьте список файлов и папок из `Movies`, `Prepared` и `Output`. Введите `YES` для удаления без корзины или нажмите Enter для отмены. Скрипт сохраняет сами рабочие папки и их `.gitkeep`. При обнаружении символической ссылки очистка останавливается.