# ============================================================
# Prepare-BluRay v2.0
# MKV / AVI / MP4 -> H264 + LPCM + SRT/SUP
# OpenBDAuth / tsMuxeR / PlayStation 5
# ============================================================

param(
    [string]$Source = (Join-Path $PSScriptRoot "Movies"),
    [string]$Output = (Join-Path $PSScriptRoot "Prepared"),

    [ValidateSet(2, 6)]
    [int]$Channels = 2,

    [ValidateSet("all", "rus", "eng")]
    [string]$AudioLanguage = "all",

    [ValidateRange(1, 51)]
    [int]$VideoQuality = 19,

    [ValidateRange(2, 25)]
    [int]$VideoBitrate = 8,

    [switch]$KeepSEI,

    [switch]$ForceCPU,

    [switch]$Clean
)

$ErrorActionPreference = "Stop"

if ($Clean) {
    function Assert-CleanupPathHasNoLinks {
        param([string]$Path)

        while ($Path) {
            try {
                $item = Get-Item -LiteralPath $Path -Force
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    throw "Cleanup stopped at a link or junction: $Path"
                }
            }
            catch [System.Management.Automation.ItemNotFoundException] {
                # The source or a work directory might not exist yet.
            }

            $Path = [IO.Path]::GetDirectoryName($Path)
        }
    }

    function Get-CleanupEntries {
        param([string]$Directory, [switch]$KeepRootMarker)

        foreach ($item in (Get-ChildItem -LiteralPath $Directory -Force | Sort-Object Name)) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Cleanup stopped at a link or junction: $($item.FullName)"
            }

            if ($item.PSIsContainer) {
                Get-CleanupEntries -Directory $item.FullName
            }
            elseif ($KeepRootMarker -and $item.Name -eq ".gitkeep") {
                continue
            }

            $item
        }
    }

    $moviesRoot = Join-Path $PSScriptRoot "Movies"
    $cleanupRoots = @(
        $moviesRoot
        (Join-Path $PSScriptRoot "Prepared")
        (Join-Path $PSScriptRoot "Output")
    )
    $sourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Source)
    Assert-CleanupPathHasNoLinks -Path $sourcePath
    $sourcePrefix = $sourcePath.TrimEnd('\') + '\'

    $entries = @(foreach ($root in $cleanupRoots) {
        if ($root -ne $moviesRoot -and (
            $sourcePath -eq $root -or
            $sourcePath.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase) -or
            $root.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)
        )) {
            throw "Cleanup directory overlaps the source path: $root"
        }

        Assert-CleanupPathHasNoLinks -Path $root
        if (Test-Path -LiteralPath $root) {
            if (-not (Test-Path -LiteralPath $root -PathType Container)) {
                throw "Cleanup path is not a directory: $root"
            }
            Get-CleanupEntries -Directory $root -KeepRootMarker
        }
    })

    if ($entries.Count -eq 0) {
        Write-Host "Nothing to clean in Movies, Prepared, or Output."
        return
    }

    Write-Host "The following entries will be permanently deleted:"
    foreach ($entry in $entries) {
        $kind = if ($entry.PSIsContainer) { "dir" } else { "file" }
        Write-Host "  [$kind] $($entry.FullName)"
    }

    if ($WhatIfPreference -or (Read-Host "Type YES to delete these entries, or press Enter to cancel") -ne "YES") {
        Write-Host "Cleanup cancelled."
        return
    }

    Assert-CleanupPathHasNoLinks -Path $sourcePath
    foreach ($entry in $entries) {
        $path = $entry.FullName
        Assert-CleanupPathHasNoLinks -Path $path
        $current = Get-Item -LiteralPath $path -Force
        if ($current.PSIsContainer -ne $entry.PSIsContainer -or
            $current.CreationTimeUtc -ne $entry.CreationTimeUtc -or
            (-not $entry.PSIsContainer -and
                ($current.Length -ne $entry.Length -or $current.LastWriteTimeUtc -ne $entry.LastWriteTimeUtc))) {
            throw "Cleanup stopped because an entry changed: $path"
        }

        if ($entry.PSIsContainer) {
            [IO.Directory]::Delete($path, $false)
        }
        else {
            [IO.File]::Delete($path)
        }
    }

    Write-Host "Cleanup complete. Deleted $($entries.Count) entries."
    return
}

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$completed = 0
$failed = 0
$totalSize = 0

# ============================================================
# DEPENDENCIES
# ============================================================

Get-Command ffmpeg, ffprobe -ErrorAction Stop | Out-Null

if (-not (Test-Path -LiteralPath $Source)) {
    throw "Source folder not found: $Source"
}

New-Item -ItemType Directory -Force -Path $Output |
    Out-Null

$encoders = & ffmpeg -hide_banner -encoders 2>$null

$hasNVENC = (
    [bool]($encoders -match "h264_nvenc") -and
    -not $ForceCPU
)

$culture = [System.Globalization.CultureInfo]::InvariantCulture

# ============================================================
# FUNCTIONS
# ============================================================

function Invoke-FFmpeg {
    param([string[]]$Arguments)

    & ffmpeg -hide_banner -nostdin -y @Arguments

    if ($LASTEXITCODE -ne 0) {
        throw "FFmpeg failed: $LASTEXITCODE"
    }
}

function Get-Language {
    param($Stream)

    $lang = $Stream.tags.language

    if (-not $lang) {
        return "und"
    }

    switch ($lang.ToLower()) {
        "ru"  { return "rus" }
        "en"  { return "eng" }
        "de"  { return "deu" }
        "ger" { return "deu" }
        "fr"  { return "fra" }
        "fre" { return "fra" }
        "uk"  { return "ukr" }
        "ja"  { return "jpn" }
        "es"  { return "spa" }
        "it"  { return "ita" }

        default {
            return ($lang -replace '[^a-zA-Z0-9_-]', '_')
        }
    }
}

# ============================================================
# FIND MOVIES
# ============================================================

$movieExtensions = @(".mkv", ".avi", ".mp4")
$movies = @(
    Get-ChildItem -LiteralPath $Source -File |
        Where-Object { $_.Extension -in $movieExtensions }
)

if ($movies.Count -eq 0) {
    Write-Warning "No MKV, AVI, or MP4 files found."
    return
}

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host " PREPARE BLU-RAY v2.0" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Source:         $Source"
Write-Host "Output:         $Output"
Write-Host "Movies found:   $($movies.Count)"
Write-Host "Audio language: $AudioLanguage"
Write-Host "Audio channels: $Channels"
Write-Host "Audio format:   LPCM 16bit / 48kHz"
Write-Host "NVIDIA NVENC:   $hasNVENC"
Write-Host "Video quality:  $VideoQuality"
Write-Host "Video bitrate:  $VideoBitrate Mbps"
Write-Host "Keep SEI:       $KeepSEI"
Write-Host "========================================"

# ============================================================
# PROCESS MOVIES
# ============================================================

foreach ($movie in $movies) {

    $movieTimer = [System.Diagnostics.Stopwatch]::StartNew()
    $generatedFiles = @()

    Write-Host ""
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "Processing: $($movie.Name)" -ForegroundColor Cyan
    Write-Host "========================================" -ForegroundColor Cyan

    try {

        $folderName = $movie.Name
        if ($movie.Extension -eq ".mkv") {
            $folderName = $movie.BaseName
        }
        $folder = Join-Path $Output $folderName

        New-Item -ItemType Directory -Force -Path $folder |
            Out-Null

        # ====================================================
        # ANALYZE SOURCE
        # ====================================================

        $probe = & ffprobe `
            -v error `
            -show_streams `
            -show_format `
            -show_chapters `
            -of json `
            $movie.FullName

        if ($LASTEXITCODE -ne 0) {
            throw "FFprobe failed."
        }

        $info = ($probe -join "`n") | ConvertFrom-Json

        $video = $info.streams |
            Where-Object {
                $_.codec_type -eq "video" -and
                $_.disposition.attached_pic -ne 1
            } |
            Select-Object -First 1

        $audio = @(
            $info.streams |
            Where-Object {
                $_.codec_type -eq "audio"
            }
        )

        $subs = @(
            $info.streams |
            Where-Object {
                $_.codec_type -eq "subtitle"
            }
        )

        if (-not $video) {
            throw "No video stream found."
        }

        $duration = [double]::Parse(
            [string]$info.format.duration,
            $culture
        )

        $width = [int]$video.width
        $height = [int]$video.height

        Write-Host "Video codec:    $($video.codec_name)"
        Write-Host "Resolution:     ${width}x${height}"
        Write-Host "Frame rate:     $($video.avg_frame_rate)"
        Write-Host "Pixel format:   $($video.pix_fmt)"
        Write-Host "Audio tracks:   $($audio.Count)"
        Write-Host "Subtitles:      $($subs.Count)"

        Write-Host ("Duration:       {0}" -f `
            [TimeSpan]::FromSeconds($duration).ToString("hh\:mm\:ss"))

        # ====================================================
        # FILTER AUDIO LANGUAGES
        # ====================================================

        if ($AudioLanguage -ne "all") {

            $audio = @(
                $audio | Where-Object {
                    (Get-Language $_) -eq $AudioLanguage
                }
            )

            if ($audio.Count -eq 0) {
                throw "No audio tracks with language: $AudioLanguage"
            }
        }

        # ====================================================
        # HDR CHECK
        # ====================================================

        $isHDR = (
            $video.color_transfer -eq "smpte2084" -or
            $video.color_transfer -eq "arib-std-b67"
        )

        if ($isHDR) {
            throw "HDR detected. HDR-to-SDR tone mapping required."
        }

        # ====================================================
        # VIDEO
        # ====================================================

        $videoOutput = Join-Path $folder "video.264"

        $standardResolution = (
            ($width -eq 1920 -and $height -eq 1080) -or
            ($width -eq 1280 -and $height -eq 720)
        )

        $compatibleCodec = (
            $video.codec_name -eq "h264" -and
            $video.pix_fmt -eq "yuv420p"
        )

        $squarePixels = (
            $video.sample_aspect_ratio -in @("1:1", "0:1", "N/A") -or
            -not $video.sample_aspect_ratio
        )

        # Warn about potentially unsupported FPS

        if ($video.avg_frame_rate -notin @(
            "24000/1001",
            "24/1",
            "25/1",
            "50/1",
            "60000/1001"
        )) {
            Write-Warning "Check Blu-ray compatibility of source FPS."
        }

        if ($video.avg_frame_rate -eq "25/1") {
            Write-Warning "25p is non-standard for normal Blu-ray."
        }

        # ====================================================
        # STREAM COPY
        # ====================================================

        if (
            $standardResolution -and
            $compatibleCodec -and
            $squarePixels
        ) {

            Write-Host ""
            Write-Host "[VIDEO] Copy without re-encoding" `
                -ForegroundColor Green

            if ($KeepSEI) {

                $bsf = "h264_mp4toannexb,h264_metadata=aud=insert"

            }
            else {

                $bsf = "h264_mp4toannexb,filter_units=remove_types=6,h264_metadata=aud=insert"

                Write-Host "[VIDEO] Removing old SEI headers." `
                    -ForegroundColor Yellow
            }

            Invoke-FFmpeg -Arguments @(
                "-i", $movie.FullName,
                "-map", "0:$($video.index)",
                "-c:v", "copy",
                "-bsf:v", $bsf,
                "-f", "h264",
                $videoOutput
            )
        }

        # ====================================================
        # VIDEO RE-ENCODING
        # ====================================================

        else {

            if ($width -gt 1280 -or $height -gt 720) {

                $targetWidth = 1920
                $targetHeight = 1080

            }
            else {

                $targetWidth = 1280
                $targetHeight = 720
            }

            $filter = "scale=${targetWidth}:${targetHeight}:force_original_aspect_ratio=decrease:force_divisible_by=2:reset_sar=1,pad=${targetWidth}:${targetHeight}:(ow-iw)/2:(oh-ih)/2:black,setsar=1,format=yuv420p"

            Write-Host ""
            Write-Host "[VIDEO] Re-encoding required" `
                -ForegroundColor Yellow

            Write-Host "Source: ${width}x${height}"
            Write-Host "Target: ${targetWidth}x${targetHeight}"
            Write-Host "Aspect ratio: preserved"
            Write-Host "Black borders: automatic"

            $encoded = $false

            # NVIDIA NVENC

            if ($hasNVENC) {

                Write-Host "[VIDEO] NVIDIA NVENC" `
                    -ForegroundColor Green

                try {

                    Invoke-FFmpeg -Arguments @(
                        "-i", $movie.FullName,
                        "-map", "0:$($video.index)",
                        "-vf", $filter,

                        "-c:v", "h264_nvenc",
                        "-preset", "p7",
                        "-tune", "hq",

                        "-rc", "vbr",
                        "-cq", "$VideoQuality",
                        "-b:v", "${VideoBitrate}M",
                        "-maxrate", "30M",
                        "-bufsize", "30M",

                        "-profile:v", "high",
                        "-level:v", "4.1",
                        "-pix_fmt", "yuv420p",

                        "-g", "24",
                        "-bf", "3",
                        "-refs", "4",
                        "-bluray-compat", "1",

                        "-bsf:v", "h264_metadata=aud=insert",

                        "-f", "h264",
                        $videoOutput
                    )

                    $encoded = $true

                }
                catch {

                    Write-Warning "NVENC failed. Falling back to CPU."
                }
            }

            # CPU FALLBACK

            if (-not $encoded) {

                Write-Host "[VIDEO] CPU libx264" `
                    -ForegroundColor Yellow

                Invoke-FFmpeg -Arguments @(
                    "-i", $movie.FullName,
                    "-map", "0:$($video.index)",
                    "-vf", $filter,

                    "-c:v", "libx264",
                    "-preset", "medium",
                    "-crf", "$VideoQuality",

                    "-profile:v", "high",
                    "-level:v", "4.1",
                    "-pix_fmt", "yuv420p",

                    "-maxrate", "30M",
                    "-bufsize", "30M",

                    "-x264-params", "bluray-compat=1:keyint=24:ref=4",

                    "-bsf:v", "h264_metadata=aud=insert",

                    "-f", "h264",
                    $videoOutput
                )
            }
        }

        $generatedFiles += $videoOutput

        # ====================================================
        # AUDIO
        # ====================================================

        $n = 0

        foreach ($track in $audio) {

            $n++
            $lang = Get-Language $track

            $channelCount = [Math]::Min(
                $Channels,
                [int]$track.channels
            )

            if ($channelCount -gt 2 -and $channelCount -lt 6) {
                $channelCount = 2
            }

            $estimatedSize = $duration *
                48000 *
                $channelCount *
                2

            $ext = "wav"
            $format = "wav"

            # Avoid WAV 4 GiB limit

            if ($estimatedSize -gt 4200000000) {
                $ext = "w64"
                $format = "w64"
            }

            $name = "audio_{0:D2}_{1}_{2}ch.{3}" -f `
                $n, $lang, $channelCount, $ext

            $audioOutput = Join-Path $folder $name

            Write-Host ""
            Write-Host "[AUDIO] $name" -ForegroundColor Green
            Write-Host "Source codec: $($track.codec_name)"
            Write-Host "Source channels: $($track.channels)"
            Write-Host "Output channels: $channelCount"
            Write-Host "Language: $lang"

            if ($track.tags.title) {
                Write-Host "Title: $($track.tags.title)"
            }

            Write-Host ("Estimated size: {0:N2} GB" -f `
                ($estimatedSize / 1e9))

            Invoke-FFmpeg -Arguments @(
                "-i", $movie.FullName,
                "-map", "0:$($track.index)",

                "-c:a", "pcm_s16le",
                "-af", "aresample=48000:async=1:first_pts=0",
                "-ar", "48000",
                "-ac", "$channelCount",

                "-f", $format,
                $audioOutput
            )

            $generatedFiles += $audioOutput
        }

        # ====================================================
        # SUBTITLES
        # ====================================================

        $n = 0

        foreach ($track in $subs) {

            $n++
            $lang = Get-Language $track
            $suffix = ""

            if ($track.disposition.forced -eq 1) {
                $suffix = "_forced"
            }

            $base = "sub_{0:D2}_{1}{2}" -f `
                $n, $lang, $suffix

            Write-Host ""
            Write-Host "[SUBTITLE] $base" -ForegroundColor Green
            Write-Host "Codec: $($track.codec_name)"

            if ($track.tags.title) {
                Write-Host "Title: $($track.tags.title)"
            }

            switch ($track.codec_name) {

                "hdmv_pgs_subtitle" {

                    $subOutput = Join-Path $folder "$base.sup"

                    Invoke-FFmpeg -Arguments @(
                        "-i", $movie.FullName,
                        "-map", "0:$($track.index)",
                        "-c:s", "copy",
                        "-f", "sup",
                        $subOutput
                    )

                    $generatedFiles += $subOutput
                }

                {
                    $_ -in @(
                        "subrip",
                        "ass",
                        "ssa",
                        "mov_text",
                        "webvtt"
                    )
                } {

                    $subOutput = Join-Path $folder "$base.srt"

                    Invoke-FFmpeg -Arguments @(
                        "-i", $movie.FullName,
                        "-map", "0:$($track.index)",
                        "-c:s", "srt",
                        $subOutput
                    )

                    $generatedFiles += $subOutput
                }

                default {

                    Write-Warning `
                        "Unsupported subtitle codec: $($track.codec_name)"
                }
            }
        }

        # ====================================================
        # SAVE METADATA
        # ====================================================

        $probe | Set-Content `
            -LiteralPath (Join-Path $folder "metadata.json") `
            -Encoding UTF8

        # ====================================================
        # SIZE CALCULATION
        # ====================================================

        $size = (
            $generatedFiles |
            ForEach-Object {
                (Get-Item -LiteralPath $_).Length
            } |
            Measure-Object -Sum
        ).Sum

        $totalSize += $size
        $completed++

        $movieTimer.Stop()

        Write-Host ""
        Write-Host "----------------------------------------" -ForegroundColor Green
        Write-Host "COMPLETED" -ForegroundColor Green
        Write-Host "Movie: $($movie.BaseName)"

        Write-Host ("Total size: {0:N2} GB" -f `
            ($size / 1e9))

        Write-Host ("Elapsed: {0}" -f `
            $movieTimer.Elapsed.ToString("hh\:mm\:ss"))

        Write-Host "----------------------------------------"

    }
    catch {

        $failed++

        Write-Host ""
        Write-Host "FAILED: $($movie.Name)" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red

        continue
    }
}

# ============================================================
# FINAL SUMMARY
# ============================================================

$stopwatch.Stop()

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host " FINAL SUMMARY" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

Write-Host "Movies completed: $completed" -ForegroundColor Green
Write-Host "Movies failed:    $failed"

Write-Host ("Prepared size:    {0:N2} GB" -f `
    ($totalSize / 1e9))

Write-Host ("Total time:       {0}" -f `
    $stopwatch.Elapsed.ToString("hh\:mm\:ss"))

if ($totalSize -gt 24000000000) {

    Write-Host "BD-25: Prepared files exceed safe target size!" `
        -ForegroundColor Red

}
elseif ($totalSize -gt 22500000000) {

    Write-Host "BD-25: Limited space for muxing overhead." `
        -ForegroundColor Yellow

}
else {

    Write-Host "BD-25: Estimated size looks OK." `
        -ForegroundColor Green
}

Write-Host "========================================"
