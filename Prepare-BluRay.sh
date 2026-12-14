#!/bin/bash

set -o pipefail
shopt -s nullglob

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'HELP'
Usage: bash Prepare-BluRay.sh [options]
       bash Prepare-BluRay.sh --clean

  --source DIR           MKV, AVI, or MP4 folder (default: Movies next to the script)
  --output DIR           Stream output (default: Prepared next to the script)
  --channels 2|6         Maximum audio channels (default: 2)
  --audio-language LANG  all, rus, or eng (default: all)
  --video-quality CRF    libx264 CRF from 1 to 51 (default: 19)
  --keep-sei             Preserve SEI when copying H.264
  --clean                Preview Movies, Prepared, and Output; type YES to delete
  -h, --help             Show this help
HELP
}

file_stamp() {
    if [[ $OSTYPE == darwin* ]]; then
        stat -f '%z %d %i %m %c' "$1"
    else
        stat -c '%s %d %i %y %z' "$1"
    fi
}

collect_cleanup() {
    local directory=$1 entry stamp
    [[ -d $directory && -r $directory && -x $directory && ! -L $directory ]] ||
        die "Cannot scan directory: $directory"
    for entry in "$directory"/*; do
        [[ ! -L $entry ]] || die "Cleanup stopped at a symbolic link: $entry"
        if [[ $entry == "$2/.gitkeep" && -f $entry ]]; then
            continue
        fi
        if [[ -d $entry ]]; then
            collect_cleanup "$entry" "$2"
            cleanup_kinds+=(dir)
            cleanup_stamps+=('')
        elif [[ -f $entry ]]; then
            stamp=$(file_stamp "$entry") || die "Cannot inspect: $entry"
            cleanup_kinds+=(file)
            cleanup_stamps+=("$stamp")
        else
            die "Unsupported entry: $entry"
        fi
        cleanup_paths+=("$entry")
    done
}

clean() {
    local root reply index path parent current
    local -a cleanup_paths=() cleanup_kinds=() cleanup_stamps=()
    shopt -s dotglob
    for root in "$script_dir"/{Movies,Prepared,Output}; do
        if [[ -e $root || -L $root ]]; then
            collect_cleanup "$root" "$root"
        fi
    done
    if (( ${#cleanup_paths[@]} == 0 )); then
        printf 'Nothing to clean in Movies, Prepared, or Output.\n'
        return
    fi

    printf 'The following entries will be permanently deleted:\n'
    for index in "${!cleanup_paths[@]}"; do
        printf '  [%s] %q\n' "${cleanup_kinds[index]}" "${cleanup_paths[index]}"
    done
    printf 'Type YES to delete these entries, or press Enter to cancel: '
    if ! IFS= read -r reply || [[ $reply != YES ]]; then
        printf '\nCleanup cancelled.\n'
        return
    fi

    for index in "${!cleanup_paths[@]}"; do
        path=${cleanup_paths[index]}
        parent=${path%/*}
        current=$(cd -P -- "$parent" && pwd -P) || die "Cannot check parent: $parent"
        [[ $current == "$parent" && ! -L $path ]] || die "Cleanup path changed: $path"
        if [[ ${cleanup_kinds[index]} == dir ]]; then
            # rmdir cannot remove files added after the preview.
            [[ -d $path ]] && rmdir "$path" || die "Cannot remove directory: $path"
        else
            [[ -f $path ]] || die "Cleanup file changed: $path"
            current=$(file_stamp "$path") || die "Cannot inspect: $path"
            [[ $current == "${cleanup_stamps[index]}" ]] || die "Cleanup file changed: $path"
            rm "$path" || die "Cannot remove file: $path"
        fi
    done
    printf 'Cleanup complete. Deleted %s entries.\n' "${#cleanup_paths[@]}"
}

stream_plan() {
    jq -ber --arg lang "$audio_language" --argjson channels "$channels" '
        def language:
            (.tags.language // "" | ascii_downcase) as $code
            | ({"":"und","ru":"rus","en":"eng","de":"deu","ger":"deu",
                "fr":"fra","fre":"fra","uk":"ukr","ja":"jpn","es":"spa","it":"ita"}[$code]
               // ($code | gsub("[^a-z0-9_-]"; "_")));
        def channel_count:
            ([.channels, $channels] | min) | if . > 2 and . < 6 then 2 else . end;
        (.format.duration | tonumber) as $duration
        | [.streams[] | select(.codec_type == "video" and (.disposition.attached_pic // 0) != 1)][0] as $video
        | [.streams[] | select(.codec_type == "audio" and ($lang == "all" or language == $lang))] as $audio
        | if $video == null then error("No video stream found")
          elif ($video.color_transfer == "smpte2084" or $video.color_transfer == "arib-std-b67") then
            error("HDR detected. HDR-to-SDR tone mapping required.")
          elif $lang != "all" and ($audio | length) == 0 then error("No audio tracks with language: " + $lang)
          else
            (["video", $video.index, $video.width, $video.height, $video.codec_name,
              $video.pix_fmt, ($video.sample_aspect_ratio // "N/A"), ($video.avg_frame_rate // "unknown")] | @tsv),
            ($audio[] | channel_count as $count
              | ["audio", .index, language, $count,
                 (if $duration * 96000 * $count > 4200000000 then "w64" else "wav" end)] | @tsv),
            (.streams[] | select(.codec_type == "subtitle")
              | ["subtitle", .index, language, .codec_name, (.disposition.forced // 0)] | @tsv)
          end'
}

encode_video() {
    local input=$1 index=$2 width=$3 height=$4 codec=$5 pixel_format=$6 sar=$7 fps=$8 destination=$9
    local bsf target_width target_height filter
    local -a args

    case $fps in
        25/1) printf 'Warning: check 25p compatibility on your player.\n' >&2 ;;
        24000/1001|24/1|50/1|60000/1001) ;;
        *) printf 'Warning: check Blu-ray compatibility of source FPS (%s).\n' "$fps" >&2 ;;
    esac

    if [[ $codec == h264 && $pixel_format == yuv420p &&
          ( $sar == 1:1 || $sar == 0:1 || $sar == N/A ) &&
          ( ${width}x${height} == 1920x1080 || ${width}x${height} == 1280x720 ) ]]; then
        bsf=h264_mp4toannexb
        if [[ $keep_sei == no ]]; then
            bsf+=,filter_units=remove_types=6
        fi
        printf '[VIDEO] Copy without re-encoding\n' >&2
        args=(-c:v copy -bsf:v "$bsf,h264_metadata=aud=insert")
    else
        if (( width > 1280 || height > 720 )); then
            target_width=1920
            target_height=1080
        else
            target_width=1280
            target_height=720
        fi
        filter="scale=$target_width:$target_height:force_original_aspect_ratio=decrease:force_divisible_by=2:reset_sar=1"
        filter+=",pad=$target_width:$target_height:(ow-iw)/2:(oh-ih)/2:black,setsar=1,format=yuv420p"
        printf '[VIDEO] libx264 %sx%s\n' "$target_width" "$target_height" >&2
        args=(-vf "$filter" -c:v libx264 -preset medium -crf "$video_quality"
              -profile:v high -level:v 4.1 -pix_fmt yuv420p -maxrate 30M -bufsize 30M
              -x264-params bluray-compat=1:keyint=24:ref=4 -bsf:v h264_metadata=aud=insert)
    fi
    ffmpeg -hide_banner -loglevel warning -nostdin -y -i "$input" -map "0:$index" \
        "${args[@]}" -f h264 "$destination"
}

prepare_movie() (
    local input=$1 folder=$2 probe plan stage='' kind index a b c d e f name suffix file bytes
    local audio_count=0 subtitle_count=0 size=0
    local -a subtitle_args
    probe=$(ffprobe -v error -show_streams -show_format -show_chapters -of json "$input") ||
        die "FFprobe failed: $input"
    plan=$(stream_plan <<< "$probe") || die "Cannot prepare streams: $input"
    stage=$(mktemp -d "$output/.prepare-bluray.XXXXXXXX") || die "Cannot create staging directory"
    # This directory belongs to this invocation and contains only generated files.
    trap 'rm -f -- "$stage"/*; rmdir "$stage"' EXIT

    while IFS=$'\t' read -r kind index a b c d e f; do
        case $kind in
            video)
                encode_video "$input" "$index" "$a" "$b" "$c" "$d" "$e" "$f" "$stage/video.264" ||
                    die "Video processing failed: $input"
                ;;
            audio)
                (( audio_count += 1 ))
                printf -v name 'audio_%02d_%s_%sch.%s' "$audio_count" "$a" "$b" "$c"
                printf '[AUDIO] %s\n' "$name" >&2
                ffmpeg -hide_banner -loglevel warning -nostdin -y -i "$input" -map "0:$index" \
                    -c:a pcm_s16le -af aresample=48000:async=1:first_pts=0 -ar 48000 -ac "$b" \
                    -f "$c" "$stage/$name" || die "Audio processing failed: $name"
                ;;
            subtitle)
                (( subtitle_count += 1 ))
                suffix=''
                if [[ $c == 1 ]]; then suffix=_forced; fi
                case $b in
                    hdmv_pgs_subtitle) subtitle_args=(-c:s copy -f sup); name=sup ;;
                    subrip|ass|ssa|mov_text|webvtt) subtitle_args=(-c:s srt -f srt); name=srt ;;
                    *) printf 'Warning: unsupported subtitle codec: %s\n' "$b" >&2; continue ;;
                esac
                printf -v name 'sub_%02d_%s%s.%s' "$subtitle_count" "$a" "$suffix" "$name"
                printf '[SUBTITLE] %s\n' "$name" >&2
                ffmpeg -hide_banner -loglevel warning -nostdin -y -i "$input" -map "0:$index" \
                    "${subtitle_args[@]}" "$stage/$name" || die "Subtitle processing failed: $name"
                ;;
        esac
    done <<< "$plan"

    [[ ! -L $folder ]] && mkdir -p -- "$folder" || die "Cannot use output folder: $folder"
    for file in "$stage"/*; do
        name=${file##*/}
        [[ ! -L $folder/$name && ( ! -e $folder/$name || -f $folder/$name ) ]] ||
            die "Cannot replace output: $folder/$name"
        bytes=$(file_stamp "$file") || die "Cannot read size: $file"
        (( size += ${bytes%% *} ))
    done
    [[ ! -L $folder/metadata.json && ( ! -e $folder/metadata.json || -f $folder/metadata.json ) ]] ||
        die "Cannot replace output: $folder/metadata.json"
    printf '%s\n' "$probe" > "$stage/metadata.json" || die "Cannot write metadata: $input"
    for file in "$stage"/*; do
        mv -f -- "$file" "$folder/${file##*/}" || die "Cannot save output: $file"
    done
    printf '%s\n' "$size"
)

script_dir=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) ||
    die 'Cannot locate the script directory'
source=$script_dir/Movies
output=$script_dir/Prepared
channels=2
audio_language=all
video_quality=19
keep_sei=no

if [[ ${1:-} == --clean ]]; then
    (( $# == 1 )) || die '--clean is a separate command'
    clean
    exit $?
fi

while (( $# )); do
    case $1 in
        --source|--output|--channels|--audio-language|--video-quality)
            [[ $# -ge 2 && -n $2 && $2 != --* ]] || die "Missing value for $1"
            case $1 in
                --source) source=$2 ;;
                --output) output=$2 ;;
                --channels) channels=$2 ;;
                --audio-language) audio_language=$2 ;;
                --video-quality) video_quality=$2 ;;
            esac
            shift 2
            ;;
        --keep-sei) keep_sei=yes; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "Unknown option: $1 (see --help)" ;;
    esac
done

[[ $channels == 2 || $channels == 6 ]] || die '--channels must be 2 or 6'
[[ $audio_language == all || $audio_language == rus || $audio_language == eng ]] ||
    die '--audio-language must be all, rus, or eng'
[[ $video_quality =~ ^([1-9]|[1-4][0-9]|5[01])$ ]] || die '--video-quality must be 1 through 51'

for command in ffmpeg ffprobe jq; do
    command -v "$command" >/dev/null || die "Required command not found: $command"
done
source=$(cd -P -- "$source" && pwd -P) || die 'Cannot open source directory'
mkdir -p -- "$output" || die "Cannot create output directory: $output"
output=$(cd -P -- "$output" && pwd -P) || die 'Cannot open output directory'

completed=0
failed=0
total_size=0
start=$SECONDS
for movie in "$source"/*; do
    [[ -f $movie ]] || continue
    name=${movie##*/}
    case $name in
        *.[mM][kK][vV]) folder_name=${name%.*} ;;
        *.[aA][vV][iI]|*.[mM][pP]4) folder_name=$name ;;
        *) continue ;;
    esac
    printf '\nProcessing: %s\n' "$name"
    if size=$(prepare_movie "$movie" "$output/$folder_name"); then
        (( completed += 1, total_size += size ))
    else
        (( failed += 1 ))
    fi
done
if (( completed + failed == 0 )); then
    printf 'No MKV, AVI, or MP4 files found in %s.\n' "$source"
    exit 0
fi
printf '\nMovies completed: %d\nMovies failed:    %d\nElapsed:          %ds\n' \
    "$completed" "$failed" "$((SECONDS - start))"
LC_ALL=C awk -v bytes="$total_size" 'BEGIN { printf "Prepared size:    %.2f GB\n", bytes / 1e9 }'
if (( total_size > 24000000000 )); then
    printf 'BD-25: Prepared files exceed safe target size.\n'
elif (( total_size > 22500000000 )); then
    printf 'BD-25: Limited space for muxing overhead.\n'
fi
(( failed == 0 ))
