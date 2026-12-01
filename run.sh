#!/bin/bash
#
# Docker script to configure and start the ScribeCrate transcription server
#
# DO NOT RUN THIS SCRIPT ON YOUR PC OR MAC! THIS IS ONLY MEANT TO BE RUN
# IN A CONTAINER!
#
# This file is part of the ScribeCrate Docker image, available at:
# https://github.com/hwdsl2/scribecrate
#
# Copyright (C) 2026 Lin Song <linsongui@gmail.com>
#
# This work is licensed under the MIT License
# See: https://opensource.org/licenses/MIT

export PATH="/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

exiterr()  { echo "Error: $1" >&2; exit 1; }
nospaces() { printf '%s' "$1" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'; }
noquotes() { printf '%s' "$1" | sed -e 's/^"\(.*\)"$/\1/' -e "s/^'\(.*\)'$/\1/"; }

check_port() {
  printf '%s' "$1" | tr -d '\n' | grep -Eq '^[0-9]+$' \
  && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

check_ip() {
  IP_REGEX='^(([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])\.){3}([0-9]|[1-9][0-9]|1[0-9]{2}|2[0-4][0-9]|25[0-5])$'
  printf '%s' "$1" | tr -d '\n' | grep -Eq "$IP_REGEX"
}

fetch_public_ip() {
  local ip_addr ip_url
  for ip_url in https://ipv4.icanhazip.com https://api.ipify.org; do
    ip_addr=$(curl -q -4fsS --max-time 10 "$ip_url" 2>/dev/null) || continue
    ip_addr=${ip_addr%$'\r'}
    [[ "$ip_addr" != *$'\n'* && "$ip_addr" != *$'\r'* ]] || continue
    if check_ip "$ip_addr"; then
      printf '%s' "$ip_addr"
      return 0
    fi
  done
  return 1
}

# Strict parsing for the decoding controls. Keep the existing
# nospaces/noquotes behavior unchanged for all legacy settings.
normalize_decoding_option() {
  local value="$1" whitespace=$' \t\r\n\v\f'
  value="${value#"${value%%[!"$whitespace"]*}"}"
  value="${value%"${value##*[!"$whitespace"]}"}"
  if [[ ${#value} -ge 2 && ( "$value" == \"*\" || "$value" == \'*\' ) ]]; then
    value="${value:1:${#value}-2}"
    value="${value#"${value%%[!"$whitespace"]*}"}"
    value="${value%"${value##*[!"$whitespace"]}"}"
  fi
  printf '%s' "$value"
}

configure_decoding_options() {
  local condition ngram LC_ALL=C
  condition=$(normalize_decoding_option "${WHISPER_CONDITION_ON_PREVIOUS_TEXT:-}")
  condition=$(printf '%s' "$condition" | LC_ALL=C tr '[:upper:]' '[:lower:]')
  case "$condition" in
    '') condition=true ;;
    true|false) ;;
    *) exiterr "WHISPER_CONDITION_ON_PREVIOUS_TEXT must be true or false." ;;
  esac
  ngram=$(normalize_decoding_option "${WHISPER_NO_REPEAT_NGRAM_SIZE:-}")
  [ -n "$ngram" ] || ngram=0
  # Bash's full-string regex and length-first decimal comparison avoid
  # accepting extra lines, locale-dependent digits, or integer overflow.
  # shellcheck disable=SC2071
  if [[ ! "$ngram" =~ ^(0|[1-9][0-9]*)$ ]] || [ "${#ngram}" -gt 10 ] \
    || { [ "${#ngram}" -eq 10 ] && [[ "$ngram" > 2147483647 ]]; }; then
    exiterr "WHISPER_NO_REPEAT_NGRAM_SIZE must be an integer from 0 to 2147483647 without signs or leading zeros."
  fi
  export WHISPER_CONDITION_ON_PREVIOUS_TEXT="$condition"
  export WHISPER_NO_REPEAT_NGRAM_SIZE="$ngram"
}
# End strict decoding option helpers.

# Use the same normalization as the decoding settings, without changing legacy
# WHISPER_THREADS parsing or turning an unused inherited value into an override.
valid_diarization_threads() {
  local value="$1" LC_ALL=C
  # shellcheck disable=SC2071
  [[ "$value" =~ ^[1-9][0-9]*$ && ${#value} -le 10 ]] \
    && { [ "${#value}" -lt 10 ] || [[ "$value" < 2147483648 ]]; }
}

configure_diarization_threads() {
  local threads enabled LC_ALL=C
  threads=$(normalize_decoding_option "${WHISPER_DIARIZE_THREADS:-}")
  if [ -n "$threads" ]; then
    valid_diarization_threads "$threads" \
      || exiterr "WHISPER_DIARIZE_THREADS must be an integer from 1 to 2147483647 without signs or leading zeros."
  else
    enabled=$(printf '%s' "${WHISPER_DIARIZATION:-}" | LC_ALL=C tr '[:upper:]' '[:lower:]')
    if [ "$enabled" = true ]; then
      valid_diarization_threads "$WHISPER_THREADS" \
        || exiterr "Inherited WHISPER_THREADS must be from 1 to 2147483647 for diarization; set WHISPER_DIARIZE_THREADS explicitly."
    fi
  fi
  export WHISPER_DIARIZE_THREADS="$threads"
}

# Speaker embedding model filename from the sherpa-onnx speaker-recongition-models
# release. Keep this shell list in sync with diarization_models.EMBEDDING_MODELS.
DIARIZE_EMBEDDING_MODELS="\
  3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx \
  3dspeaker_speech_campplus_sv_zh-cn_16k-common.onnx \
  3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx \
  3dspeaker_speech_eres2net_base_200k_sv_zh-cn_16k-common.onnx \
  3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx \
  3dspeaker_speech_eres2net_large_sv_zh-cn_3dspeaker_16k.onnx \
  3dspeaker_speech_eres2net_sv_en_voxceleb_16k.onnx \
  3dspeaker_speech_eres2net_sv_zh-cn_16k-common.onnx \
  3dspeaker_speech_eres2netv2_sv_zh-cn_16k-common.onnx \
  nemo_en_speakerverification_speakernet.onnx \
  nemo_en_titanet_large.onnx \
  nemo_en_titanet_small.onnx \
  wespeaker_en_voxceleb_CAM++.onnx \
  wespeaker_en_voxceleb_CAM++_LM.onnx \
  wespeaker_en_voxceleb_resnet152_LM.onnx \
  wespeaker_en_voxceleb_resnet221_LM.onnx \
  wespeaker_en_voxceleb_resnet293_LM.onnx \
  wespeaker_en_voxceleb_resnet34.onnx \
  wespeaker_en_voxceleb_resnet34_LM.onnx \
  wespeaker_zh_cnceleb_resnet34.onnx \
  wespeaker_zh_cnceleb_resnet34_LM.onnx"

configure_diarization_embedding_model() {
  local model candidate valid=""
  model=$(normalize_decoding_option "${WHISPER_DIARIZE_EMBEDDING_MODEL:-}")
  [ -n "$model" ] || model=3dspeaker_speech_eres2net_base_sv_zh-cn_3dspeaker_16k.onnx
  for candidate in $DIARIZE_EMBEDDING_MODELS; do
    if [ "$model" = "$candidate" ]; then
      export WHISPER_DIARIZE_EMBEDDING_MODEL="$model"
      return 0
    fi
    valid="${valid:+$valid, }$candidate"
  done
  exiterr "WHISPER_DIARIZE_EMBEDDING_MODEL must be one of: $valid"
}
# End strict diarization option helpers.

# Source bind-mounted env file if present (takes precedence over --env-file)
if [ -f /whisper.env ]; then
  # shellcheck disable=SC1091
  . /whisper.env
fi

if [ ! -f "/.dockerenv" ] && [ ! -f "/run/.containerenv" ] \
  && [ -z "$KUBERNETES_SERVICE_HOST" ] \
  && ! head -n 1 /proc/1/sched 2>/dev/null | grep -q '^run\.sh '; then
  exiterr "This script ONLY runs in a container (e.g. Docker, Podman)."
fi

WHISPER_API_KEY_WAS_SET=${WHISPER_API_KEY+x}

# Resolve explicit external inputs before normalization or persistent writes.
# Begin secret-file helpers
# Optional external inputs only. Legacy saved-key readers remain in the caller.

secret_error() { printf 'Error: %s\n' "$1" >&2; exit 1; }

secret_resolve() {
  local name="$1" kind="$2" file_name="${1}_FILE" path value LC_ALL=C header_pattern='^[ -~]+$'
  printf -v "${name}_FROM_FILE" '%s' ''
  [[ ${!file_name+x} ]] || return 0
  [[ ! ${!name+x} ]] || secret_error "$file_name conflicts with $name (even when empty)."
  path=${!file_name}
  [[ -n "$path" ]] || secret_error "$file_name must name a nonempty file path."
  [[ -f "$path" && -r "$path" && -s "$path" ]] \
    || secret_error "$file_name must name a readable, nonempty regular file."
  # read retains terminal newlines; a successful NUL-delimited read detects NUL
  # before Bash can silently discard it. Never source or evaluate secret bytes.
  if IFS= read -r -d '' value < "$path"; then
    secret_error "$file_name contains a NUL byte."
  fi
  while [[ "$value" == *$'\n' ]]; do
    value=${value%$'\n'}
    value=${value%$'\r'}
  done
  [[ -n "$value" && "$value" != *[[:cntrl:]]* ]] \
    || secret_error "$file_name must contain one nonempty line without control characters."
  # Bearer transports use RFC 6750 b64token; passwords and URLs are text.
  if [[ "$kind" == bearer && ! "$value" =~ ^[A-Za-z0-9._~+/-]+=*$ ]]; then
    secret_error "$file_name must contain a single HTTP bearer token."
  fi
  if [[ "$kind" == header && ( ! "$value" =~ $header_pattern || "$value" == ' '* || "$value" == *' ' ) ]]; then
    secret_error "$file_name must contain ASCII header data without leading or trailing spaces."
  fi
  printf -v "$name" '%s' "$value"
  printf -v "${name}_FROM_FILE" '%s' 1
  export "${name?}"
}

# A private startup snapshot lets docker exec helpers read the running key even
# after the source changes. The directory is image-owned, outside data volumes.
# /run is not assumed to be tmpfs. No live rotation or background work occurs.
secret_snapshot() {
  local directory="$1" name="$2" value="$3" enabled="$4" temporary
  if [[ "$enabled" != 1 ]]; then
    rm -f -- "$directory/$name" || secret_error "Cannot clear previous runtime secret."
    return 0
  fi
  [[ -d "$directory" && ! -L "$directory" ]] \
    || secret_error "Private runtime secret directory is unavailable."
  chmod 700 "$directory" || secret_error "Cannot secure runtime secret directory."
  temporary=$(mktemp "$directory/.secret.XXXXXX") \
    || secret_error "Cannot prepare runtime secret."
  if ! printf '%s' "$value" > "$temporary" || ! chmod 600 "$temporary" \
    || ! mv -f -- "$temporary" "$directory/$name"; then
    rm -f -- "$temporary"
    secret_error "Cannot save runtime secret."
  fi
}
# End secret-file helpers

secret_resolve WHISPER_API_KEY bearer

# Read and sanitize environment variables
WHISPER_MODEL=$(nospaces "$WHISPER_MODEL")
WHISPER_MODEL=$(noquotes "$WHISPER_MODEL")
WHISPER_LANGUAGE=$(nospaces "$WHISPER_LANGUAGE")
WHISPER_LANGUAGE=$(noquotes "$WHISPER_LANGUAGE")
WHISPER_PORT=$(nospaces "$WHISPER_PORT")
WHISPER_PORT=$(noquotes "$WHISPER_PORT")
WHISPER_DEVICE=$(nospaces "$WHISPER_DEVICE")
WHISPER_DEVICE=$(noquotes "$WHISPER_DEVICE")
WHISPER_COMPUTE_TYPE=$(nospaces "$WHISPER_COMPUTE_TYPE")
WHISPER_COMPUTE_TYPE=$(noquotes "$WHISPER_COMPUTE_TYPE")
WHISPER_THREADS=$(nospaces "$WHISPER_THREADS")
WHISPER_THREADS=$(noquotes "$WHISPER_THREADS")
if [ "${WHISPER_API_KEY_FROM_FILE:-}" != 1 ]; then
  WHISPER_API_KEY=$(nospaces "$WHISPER_API_KEY")
  WHISPER_API_KEY=$(noquotes "$WHISPER_API_KEY")
fi
WHISPER_LOG_LEVEL=$(nospaces "$WHISPER_LOG_LEVEL")
WHISPER_LOG_LEVEL=$(noquotes "$WHISPER_LOG_LEVEL")
WHISPER_BEAM=$(nospaces "$WHISPER_BEAM")
WHISPER_BEAM=$(noquotes "$WHISPER_BEAM")
WHISPER_MAX_REQUEST_BEAM=$(nospaces "$WHISPER_MAX_REQUEST_BEAM")
WHISPER_MAX_REQUEST_BEAM=$(noquotes "$WHISPER_MAX_REQUEST_BEAM")
WHISPER_MAX_UPLOAD_MB=$(nospaces "$WHISPER_MAX_UPLOAD_MB")
WHISPER_MAX_UPLOAD_MB=$(noquotes "$WHISPER_MAX_UPLOAD_MB")
WHISPER_LOCAL_ONLY=$(nospaces "$WHISPER_LOCAL_ONLY")
WHISPER_LOCAL_ONLY=$(noquotes "$WHISPER_LOCAL_ONLY")
WHISPER_WORD_TIMESTAMPS=$(nospaces "$WHISPER_WORD_TIMESTAMPS")
WHISPER_WORD_TIMESTAMPS=$(noquotes "$WHISPER_WORD_TIMESTAMPS")
WHISPER_DIARIZATION=$(nospaces "$WHISPER_DIARIZATION")
WHISPER_DIARIZATION=$(noquotes "$WHISPER_DIARIZATION")
WHISPER_DIARIZE_NUM_SPEAKERS=$(nospaces "$WHISPER_DIARIZE_NUM_SPEAKERS")
WHISPER_DIARIZE_NUM_SPEAKERS=$(noquotes "$WHISPER_DIARIZE_NUM_SPEAKERS")
WHISPER_DIARIZE_THRESHOLD=$(nospaces "$WHISPER_DIARIZE_THRESHOLD")
WHISPER_DIARIZE_THRESHOLD=$(noquotes "$WHISPER_DIARIZE_THRESHOLD")

# Save whether the user explicitly set WHISPER_COMPUTE_TYPE (used below
# to auto-select float16 for CUDA when no explicit type was provided).
_USER_COMPUTE_TYPE="$WHISPER_COMPUTE_TYPE"

# Apply defaults
[ -z "$WHISPER_MODEL" ]        && WHISPER_MODEL=base
[ -z "$WHISPER_LANGUAGE" ]     && WHISPER_LANGUAGE=auto
[ -z "$WHISPER_PORT" ]         && WHISPER_PORT=9000
[ -z "$WHISPER_DEVICE" ]       && WHISPER_DEVICE=cpu
[ -z "$WHISPER_COMPUTE_TYPE" ] && WHISPER_COMPUTE_TYPE=int8
[ -z "$WHISPER_THREADS" ]      && WHISPER_THREADS=2
[ -z "$WHISPER_LOG_LEVEL" ]    && WHISPER_LOG_LEVEL=INFO
[ -z "$WHISPER_BEAM" ]         && WHISPER_BEAM=5
[ -z "$WHISPER_MAX_REQUEST_BEAM" ] && WHISPER_MAX_REQUEST_BEAM=10
[ -z "$WHISPER_MAX_UPLOAD_MB" ] && WHISPER_MAX_UPLOAD_MB=1024
[ -z "$WHISPER_DIARIZE_NUM_SPEAKERS" ] && WHISPER_DIARIZE_NUM_SPEAKERS=-1
[ -z "$WHISPER_DIARIZE_THRESHOLD" ]    && WHISPER_DIARIZE_THRESHOLD=0.5

# Validate port
if ! check_port "$WHISPER_PORT"; then
  exiterr "WHISPER_PORT must be an integer between 1 and 65535."
fi

# Validate model name
case "$WHISPER_MODEL" in
  tiny|tiny.en|base|base.en|small|small.en|medium|medium.en|\
  large-v1|large-v2|large-v3|large-v3-turbo|turbo) ;;
  *) exiterr "WHISPER_MODEL '$WHISPER_MODEL' is not recognized. Valid options: tiny, tiny.en, base, base.en, small, small.en, medium, medium.en, large-v1, large-v2, large-v3, large-v3-turbo, turbo" ;;
esac

# Validate device
case "$WHISPER_DEVICE" in
  cpu|cuda) ;;
  auto)
    # Auto-detect: use CUDA if an NVIDIA GPU is available, otherwise fall back to CPU
    if [ -e /dev/nvidia0 ] || nvidia-smi >/dev/null 2>&1; then
      WHISPER_DEVICE=cuda
    else
      WHISPER_DEVICE=cpu
    fi
    ;;
  *) exiterr "WHISPER_DEVICE must be one of: cpu, cuda, auto." ;;
esac

# Adjust default compute type for CUDA (float16 is optimal on GPU)
if [ "$WHISPER_DEVICE" = "cuda" ] && [ -z "$_USER_COMPUTE_TYPE" ]; then
  WHISPER_COMPUTE_TYPE=float16
fi

# Validate compute type
case "$WHISPER_COMPUTE_TYPE" in
  int8|int8_float16|int8_float32|int8_bfloat16|int16|float16|float32|bfloat16) ;;
  *) exiterr "WHISPER_COMPUTE_TYPE '$WHISPER_COMPUTE_TYPE' is not valid. Use: int8, float16, float32, etc." ;;
esac

# Validate log level
case "$WHISPER_LOG_LEVEL" in
  DEBUG|INFO|WARNING|ERROR|CRITICAL) ;;
  *) exiterr "WHISPER_LOG_LEVEL must be one of: DEBUG, INFO, WARNING, ERROR, CRITICAL." ;;
esac

# Validate thread count
if ! printf '%s' "$WHISPER_THREADS" | grep -Eq '^[1-9][0-9]*$'; then
  exiterr "WHISPER_THREADS must be a positive integer."
fi

# Validate beam size
if ! printf '%s' "$WHISPER_BEAM" | grep -Eq '^[1-9][0-9]*$'; then
  exiterr "WHISPER_BEAM must be a positive integer (e.g. 1, 5)."
fi

# Validate maximum per-request beam size (0 disables the limit)
if ! printf '%s' "$WHISPER_MAX_REQUEST_BEAM" | grep -Eq '^(0|[1-9][0-9]*)$'; then
  exiterr "WHISPER_MAX_REQUEST_BEAM must be 0 (unlimited) or a positive integer."
fi

# Validate maximum upload size in MB (0 disables the limit)
if ! printf '%s' "$WHISPER_MAX_UPLOAD_MB" | grep -Eq '^(0|[1-9][0-9]*)$'; then
  exiterr "WHISPER_MAX_UPLOAD_MB must be 0 (unlimited) or a positive integer."
fi

# Validate diarization speaker counts (-1 for auto-detect, or a positive integer)
if ! printf '%s' "$WHISPER_DIARIZE_NUM_SPEAKERS" | grep -Eq '^(-1|[1-9][0-9]*)$'; then
  exiterr "WHISPER_DIARIZE_NUM_SPEAKERS must be -1 (auto) or a positive integer."
fi

# Validate diarization clustering threshold (a non-negative number)
if ! printf '%s' "$WHISPER_DIARIZE_THRESHOLD" | grep -Eq '^[0-9]+(\.[0-9]+)?$'; then
  exiterr "WHISPER_DIARIZE_THRESHOLD must be a non-negative number (e.g. 0.5)."
fi

configure_decoding_options
configure_diarization_threads
configure_diarization_embedding_model

mkdir -p /var/lib/whisper
# Create the dedicated temp directory for audio uploads.
# TMPDIR is set to this path in the Dockerfile so that Python's tempfile module
# will automatically use it, keeping transient audio data off the main filesystem.
mkdir -p /run/whisper-temp

DATA_DIR="/var/lib/whisper"
API_KEY_FILE="${DATA_DIR}/.api_key"
AUTH_ENABLED_FILE="${DATA_DIR}/.auth_enabled"
AUTO_API_KEY_MARKER="${DATA_DIR}/.auto_api_key_created"
USAGE_STATE_DIR="${DATA_DIR}/.whisper-usage"
USAGE_BASE_URL=${WHISPER_USAGE_BASE_URL:-https://github.com/hwdsl2/ai-stack-extras/releases/download/v1.0.0}
data_mounted=false
data_existing=false

if grep -q " ${DATA_DIR} " /proc/mounts 2>/dev/null; then
  data_mounted=true
fi
if $data_mounted && find "$DATA_DIR" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null | grep -q .; then
  data_existing=true
fi

usage_arch() {
  local arch
  arch=$(uname -m 2>/dev/null || printf 'unknown')
  case "$arch" in
    x86_64|amd64) printf 'amd64' ;;
    aarch64|arm64) printf 'arm64' ;;
    *) printf 'other' ;;
  esac
}

fetch_usage_asset() {
  local asset base_url
  asset=$1
  base_url=${USAGE_BASE_URL%/}
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --max-time 5 --retry 1 --retry-max-time 7 -o - "$base_url/$asset" >/dev/null 2>&1
  elif command -v wget >/dev/null 2>&1; then
    wget -q -T 5 -O /dev/null "$base_url/$asset" >/dev/null 2>&1
  else
    return 1
  fi
}

usage_valid_version() {
  case "$1" in
    ''|*[!A-Za-z0-9._:+-]*) return 1 ;;
  esac
  [ "${#1}" -le 128 ]
}

usage_valid_time() {
  case "$1" in
    ''|*[!0-9]*|0[0-9]*) return 1 ;;
  esac
  [ "${#1}" -le 10 ]
}

usage_read_version() (
  [ -e "$1" ] || return 0
  [ -f "$1" ] && [ -r "$1" ] || return 1
  usage_version=$(head -c 256 "$1" | tr '\000' '?') || return 1
  [ "${#usage_version}" -lt 256 ] || return 1
  usage_version=$(printf '%s' "$usage_version" | tr -d '[:space:]') || return 1
  [ -z "$usage_version" ] || usage_valid_version "$usage_version" || return 1
  printf '%s' "$usage_version"
)

usage_write_state() (
  # The temporary file and the destination are in the same directory.
  usage_temp=$(mktemp .usage.XXXXXX) || return 1
  trap 'rm -f -- "$usage_temp"' 0
  printf '%s\n' "$3" > "$usage_temp" &&
    chmod "$2" "$usage_temp" &&
    mv -fT -- "$usage_temp" "$1"
)

usage_asset_allowed() (
  usage_candidate=$1
  shift
  for usage_label do
    case "$usage_candidate" in
      "$usage_deploy-$usage_label"|"$usage_upgrade-$usage_label") return 0 ;;
    esac
  done
  return 1
)

report_usage_stream() (
  usage_marker=$1 usage_build=$2 usage_existing=$3 usage_disabled=$4
  usage_deploy=$5 usage_upgrade=$6 usage_labels=$7
  shift 6
  usage_pending="${usage_marker%.version}.pending"
  usage_lock="${usage_marker%.version}.lock"
  export LC_ALL=C
  umask 077

  [ ! -L "$USAGE_STATE_DIR" ] || return 0
  if [ "$usage_disabled" = 1 ] && [ ! -e "$USAGE_STATE_DIR/$usage_pending" ] &&
      [ ! -L "$USAGE_STATE_DIR/$usage_pending" ]; then
    return 0
  fi
  mkdir -p -- "$USAGE_STATE_DIR" && CDPATH='' cd -- "$USAGE_STATE_DIR" || return 0
  # Keep the lock inode in place and let the kernel release it at exit.
  if command -v flock >/dev/null 2>&1; then
    [ ! -L "$usage_lock" ] && mkdir -p -- "$usage_lock" || return 0
    usage_lock_file="$usage_lock/lock"
    [ ! -L "$usage_lock_file" ] && { [ ! -e "$usage_lock_file" ] || [ -f "$usage_lock_file" ]; } || return 0
    exec 9>> "$usage_lock_file" || return 0
    flock -n 9 || return 0
  fi

  if [ "$usage_disabled" = 1 ]; then
    rm -f -- "$usage_pending"
    return 0
  fi

  usage_valid_version "$usage_build" || return 0
  [ ! -L "$usage_marker" ] || return 0
  usage_previous=$(usage_read_version "$usage_marker") || return 0
  usage_current_asset=
  if [ "$usage_build" != "$usage_previous" ]; then
    if [ -z "$usage_previous" ] && [ "$usage_existing" = false ]; then
      usage_current_asset="$usage_deploy-$usage_labels"
    else
      usage_current_asset="$usage_upgrade-$usage_labels"
    fi
  fi

  usage_report_build=$usage_build
  usage_report_asset=$usage_current_asset
  usage_last_attempt=
  [ ! -L "$usage_pending" ] || return 0
  if [ -e "$usage_pending" ]; then
    [ -f "$usage_pending" ] && [ -r "$usage_pending" ] || return 0
    # The sentinel preserves trailing newlines for the one-line format check.
    usage_record=$(
      head -c 512 "$usage_pending" | tr '\000' '?'
      printf '.'
    ) || return 0
    IFS='|' read -r usage_format usage_saved_build usage_saved_previous usage_saved_asset usage_saved_time <<EOF_PENDING
$usage_record
EOF_PENDING
    [ "$usage_format" = 1 ] &&
      [ "$usage_record" = "$usage_format|$usage_saved_build|$usage_saved_previous|$usage_saved_asset|$usage_saved_time
." ] &&
      usage_valid_version "$usage_saved_build" &&
      { [ -z "$usage_saved_previous" ] || usage_valid_version "$usage_saved_previous"; } &&
      usage_asset_allowed "$usage_saved_asset" "$@" &&
      usage_valid_time "$usage_saved_time" || return 0

    if [ "$usage_previous" = "$usage_saved_build" ] || [ "$usage_previous" != "$usage_saved_previous" ]; then
      # A previous send or an older image already wrote a newer marker.
      rm -f -- "$usage_pending" || return 0
    else
      usage_report_build=$usage_saved_build
      usage_report_asset=$usage_saved_asset
      usage_last_attempt=$usage_saved_time
    fi
  fi
  [ -n "$usage_report_asset" ] || return 0

  usage_now=$(date +%s) && usage_valid_time "$usage_now" || return 0
  if [ -n "$usage_last_attempt" ]; then
    if [ "$usage_now" -lt "$usage_last_attempt" ]; then
      # Rebase the cooldown if the system clock moved backwards.
      usage_write_state "$usage_pending" 0600 "1|$usage_report_build|$usage_previous|$usage_report_asset|$usage_now"
      return 0
    fi
    [ "$((usage_now - usage_last_attempt))" -ge 900 ] || return 0
  fi
  usage_write_state "$usage_pending" 0600 "1|$usage_report_build|$usage_previous|$usage_report_asset|$usage_now" || return 0

  usage_delivered=false
  # Keep the lock in this shell, even if the client starts another process.
  if fetch_usage_asset "$usage_report_asset" 9<&-; then
    usage_delivered=true
  fi
  # An older image does not take this lock. Respect any marker it advanced.
  [ ! -L "$usage_marker" ] || return 0
  usage_after=$(usage_read_version "$usage_marker") || return 0
  [ "$usage_after" = "$usage_previous" ] || return 0

  if $usage_delivered; then
    usage_write_state "$usage_marker" 0644 "$usage_report_build" && rm -f -- "$usage_pending"
  elif [ "$usage_report_build" != "$usage_build" ] && [ -n "$usage_current_asset" ]; then
    # Give the old report its next attempt before letting a new build replace it.
    usage_write_state "$usage_pending" 0600 "1|$usage_build|$usage_previous|$usage_current_asset|$usage_now"
  fi
  return 0
) 2>/dev/null

report_usage_counts() {
  local current_version accel arch
  $data_mounted || return 0

  current_version="${IMAGE_FLAVOR:-unknown}-${IMAGE_VER:-unknown}"
  case "${IMAGE_FLAVOR:-}" in
    cuda) accel=cuda ;;
    *) accel=cpu ;;
  esac
  arch=$(usage_arch)
  report_usage_stream "whisper.version" "$current_version" "$data_existing" \
    "${WHISPER_DISABLE_USAGE_COUNTS:-0}" cu-v1-whisper-deploy cu-v1-whisper-upgrade "$accel-$arch" \
    cpu-amd64 cpu-arm64 cpu-other cuda-amd64 cuda-arm64 cuda-other || true
}

if [ "${WHISPER_API_KEY_FROM_FILE:-}" = 1 ]; then
  : # Keep the existing persistent key for rollback to legacy sources.
elif [ -n "$WHISPER_API_KEY" ]; then
  printf '%s' "$WHISPER_API_KEY" > "$API_KEY_FILE"
  chmod 600 "$API_KEY_FILE"
elif [ -z "$WHISPER_API_KEY_WAS_SET" ] && [ -f "$API_KEY_FILE" ]; then
  WHISPER_API_KEY=$(cat "$API_KEY_FILE")
elif [ -z "$WHISPER_API_KEY_WAS_SET" ] && $data_mounted && ! $data_existing; then
  WHISPER_API_KEY="whisper-$(head -c 32 /dev/urandom | od -A n -t x1 | tr -d ' \n' | head -c 48)"
  printf '%s' "$WHISPER_API_KEY" > "$API_KEY_FILE"
  chmod 600 "$API_KEY_FILE"
  printf '%s\n' "true" > "$AUTO_API_KEY_MARKER"
  chmod 600 "$AUTO_API_KEY_MARKER"
fi
if [ -n "$WHISPER_API_KEY" ]; then
  printf '%s' "1" > "$AUTH_ENABLED_FILE"
else
  printf '%s' "0" > "$AUTH_ENABLED_FILE"
fi

secret_snapshot /run/whisper-secrets api_key "$WHISPER_API_KEY" "${WHISPER_API_KEY_FROM_FILE:-}"

# Determine server address for display
public_ip=$(fetch_public_ip) || public_ip=""
if check_ip "$public_ip"; then
  server_addr="$public_ip"
else
  server_addr="<server ip>"
fi

# Export all config for the Python API server
export WHISPER_MODEL
export WHISPER_LANGUAGE
export WHISPER_PORT
export WHISPER_DEVICE
export WHISPER_COMPUTE_TYPE
export WHISPER_THREADS
export WHISPER_API_KEY
export WHISPER_LOG_LEVEL
export WHISPER_BEAM
export WHISPER_MAX_REQUEST_BEAM
export WHISPER_MAX_UPLOAD_MB
export WHISPER_LOCAL_ONLY
export WHISPER_WORD_TIMESTAMPS
export WHISPER_DIARIZATION
export WHISPER_DIARIZE_NUM_SPEAKERS
export WHISPER_DIARIZE_THRESHOLD
# Point faster-whisper / HuggingFace Hub at the persistent Docker volume
export HF_HOME=/var/lib/whisper

# Persist config values so whisper_manage can read them without the env file
printf '%s' "$WHISPER_PORT"  > /var/lib/whisper/.port
printf '%s' "$WHISPER_MODEL" > /var/lib/whisper/.model
printf '%s' "$WHISPER_DIARIZE_EMBEDDING_MODEL" > /var/lib/whisper/.diarize_embedding_model
printf '%s' "$server_addr"   > /var/lib/whisper/.server_addr

echo
echo "ScribeCrate - https://github.com/hwdsl2/scribecrate"

if ! grep -q " /var/lib/whisper " /proc/mounts 2>/dev/null; then
  echo
  echo "Note: /var/lib/whisper is not mounted. Model files will be lost on"
  echo "      container removal. Mount a Docker volume at /var/lib/whisper"
  echo "      to persist the downloaded model across container restarts."
  if [ -z "$WHISPER_API_KEY" ] && [ -z "$WHISPER_API_KEY_WAS_SET" ]; then
    echo "      API key authentication was not auto-enabled because the"
    echo "      data directory is not persistent."
  fi
elif [ -z "$WHISPER_API_KEY" ] && [ -z "$WHISPER_API_KEY_WAS_SET" ] && $data_existing; then
  echo
  echo "Warning: Existing ScribeCrate data was found but no API key is configured."
  echo "         Preserving no-auth behavior for backward compatibility."
  echo "         Set WHISPER_API_KEY to enable authentication."
fi

echo
echo "Starting ScribeCrate transcription server..."
echo "  Model:    $WHISPER_MODEL"
echo "  Device:   $WHISPER_DEVICE ($WHISPER_COMPUTE_TYPE)"
echo "  Language: $WHISPER_LANGUAGE"
echo "  Port:     $WHISPER_PORT"
echo "  Beam:     $WHISPER_BEAM"
echo "  Max request beam: $WHISPER_MAX_REQUEST_BEAM"
if [ -n "$WHISPER_LOCAL_ONLY" ]; then
  echo "  Mode:     local-only (no automatic model downloads)"
fi
if [ "$(echo "$WHISPER_DIARIZATION" | tr '[:upper:]' '[:lower:]')" = "true" ]; then
  echo "  Diarize:  enabled"
fi

if [ -z "$WHISPER_LOCAL_ONLY" ]; then
  # Determine the expected HuggingFace cache directory for the active model.
  # large-v3-turbo and its alias 'turbo' are hosted under mobiuslabsgmbh on HF,
  # not under Systran, so their cache directory name differs from other models.
  _model_in_cache() {
    local m="$1"
    [ -d "/var/lib/whisper/models--Systran--faster-whisper-${m}" ] && return 0
    [ -d "/var/lib/whisper/models--openai--whisper-${m}" ] && return 0
    case "$m" in
      large-v3-turbo|turbo)
        [ -d "/var/lib/whisper/models--mobiuslabsgmbh--faster-whisper-large-v3-turbo" ] && return 0
        ;;
    esac
    return 1
  }
  if ! _model_in_cache "$WHISPER_MODEL"; then
    echo
    echo "Note: Model '$WHISPER_MODEL' not found in cache. It will be downloaded"
    echo "      from HuggingFace on first start. This may take several minutes."
  fi
fi
echo

# Graceful shutdown — registered before starting the server so any SIGTERM
# received during the model-download startup phase is handled cleanly.
cleanup() {
  echo
  echo "Stopping ScribeCrate server..."
  kill "${WHISPER_PID:-}" 2>/dev/null
  wait "${WHISPER_PID:-}" 2>/dev/null
  exit 0
}
trap cleanup INT TERM

# Resolve startup time from the shared model-download budget.
startup_timeout=$(python3 - <<'PYEOF'
import os
import sys
sys.path.insert(0, "/opt/src")
from diarization_models import startup_timeout_seconds
print(startup_timeout_seconds(
    diarization_enabled=os.environ.get("WHISPER_DIARIZATION", "").strip().lower() == "true",
    local_files_only=bool(os.environ.get("WHISPER_LOCAL_ONLY", "").strip()),
))
PYEOF
) || exiterr "Cannot determine the model startup timeout."

# Start the FastAPI server in the background
cd /opt/src && python3 /opt/src/api_server.py &
WHISPER_PID=$!

# Wait for the server to become ready.
# Online diarization also needs time for both ONNX downloads and their retries.
# Whisper-only and offline startup retain the original five-minute window.
wait_for_server() {
  local deadline=$((SECONDS + startup_timeout))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if ! kill -0 "$WHISPER_PID" 2>/dev/null; then
      return 1
    fi
    if curl --connect-timeout 1 --max-time 2 -sf \
      "http://127.0.0.1:${WHISPER_PORT}/health" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

if ! wait_for_server; then
  if ! kill -0 "$WHISPER_PID" 2>/dev/null; then
    echo "Error: ScribeCrate server failed to start. Check the container logs for details." >&2
  else
    echo "Error: ScribeCrate server did not become ready within ${startup_timeout} seconds." >&2
    kill "$WHISPER_PID" 2>/dev/null
  fi
  exit 1
fi

report_usage_counts

echo
echo "==========================================================="
echo " ScribeCrate transcription server is ready"
echo "==========================================================="
echo " Model:    $WHISPER_MODEL"
echo " Endpoint: http://${server_addr}:${WHISPER_PORT}"
echo "==========================================================="
echo
echo "Transcribe an audio file:"
echo "  curl http://${server_addr}:${WHISPER_PORT}/v1/audio/transcriptions \\"
if [ -n "$WHISPER_API_KEY" ]; then
  echo "    -H \"Authorization: Bearer <api-key>\" \\"
fi
echo "    -F file=@audio.mp3 -F model=whisper-1"
echo
if [ -n "$WHISPER_API_KEY" ]; then
  echo "API key authentication is enabled."
  echo "Replace <api-key> with the key from: docker exec <container> whisper_manage --getkey"
  echo
fi
echo "Interactive API docs: http://${server_addr}:${WHISPER_PORT}/docs"
echo
echo "To set up HTTPS, see: Using a reverse proxy"
echo "  https://github.com/hwdsl2/scribecrate#using-a-reverse-proxy"
echo
echo "Setup complete."
echo

# Wait for the server process to exit
wait "$WHISPER_PID"
