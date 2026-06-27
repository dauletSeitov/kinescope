#!/usr/bin/env bash

set -u

BASE_DIR="$(pwd)"
URL_FILE="${BASE_DIR}/urls.txt"
OUTPUT_DIR="${BASE_DIR}/downloads"
REPORT_FILE="${BASE_DIR}/report.tsv"
UPDATE_ONLY=0
YTDLP_BIN=""
JS_RUNTIME_NAME=""
JS_RUNTIME_PATH=""
REPORT_DELIMITER=';'
STATE_SUCCESS='SUCCESS'
STATE_ERROR='ERROR'

declare -a YTDLP_ARGS=()

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

sanitize_report_field() {
  local value="$1"
  value="${value//$'\r'/ }"
  value="${value//$'\n'/ }"
  value="${value//;/,}"
  printf '%s' "$value"
}

write_report_snapshot() {
  local report_dir temp_report url

  report_dir="$(dirname "$REPORT_FILE")"
  mkdir -p "$report_dir"
  temp_report="$(mktemp "${report_dir}/report.tmp.XXXXXX")"

  {
    for url in "${URLS[@]}"; do
      printf '%s%s%s%s%s\n' \
        "$url" \
        "$REPORT_DELIMITER" \
        "${STATUS_MAP[$url]:-$STATE_ERROR}" \
        "$REPORT_DELIMITER" \
        "$(sanitize_report_field "${REASON_MAP[$url]:-}")"
    done
  } > "$temp_report"

  mv "$temp_report" "$REPORT_FILE"
}

extract_host() {
  local url="$1"
  url="${url#*://}"
  url="${url%%/*}"
  url="${url%%\?*}"
  url="${url%%\#*}"
  url="${url%%:*}"
  printf '%s' "$url"
}

host_resolves() {
  local host="$1"

  if [[ -z "$host" ]]; then
    return 1
  fi

  if command -v getent >/dev/null 2>&1; then
    getent ahosts "$host" >/dev/null 2>&1
    return $?
  fi

  return 0
}

extract_failure_reason() {
  local log_file="$1"
  local error_line

  while IFS= read -r line || [[ -n "$line" ]]; do
    if [[ "$line" == ERROR:* ]]; then
      error_line="${line#ERROR: }"
    fi
  done < "$log_file"

  if [[ -n "$error_line" ]]; then
    sanitize_report_field "$error_line"
    return 0
  fi

  printf '%s' "yt-dlp failed"
}

warn_if_old_ytdlp() {
  local version version_date version_epoch now_epoch age_days

  version="$("$YTDLP_BIN" --version 2>/dev/null || true)"
  if [[ ! "$version" =~ ^([0-9]{4})\.([0-9]{2})\.([0-9]{2})$ ]]; then
    return
  fi

  version_date="${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]}"
  version_epoch="$(date -d "$version_date" +%s 2>/dev/null || true)"
  now_epoch="$(date +%s 2>/dev/null || true)"

  if [[ -z "$version_epoch" || -z "$now_epoch" ]]; then
    return
  fi

  age_days=$(((now_epoch - version_epoch) / 86400))
  if (( age_days > 180 )); then
    echo "Warning: yt-dlp version $version looks old (${age_days} days)." >&2
    echo "Warning: If YouTube downloads fail, update yt-dlp first." >&2
  fi
}

select_ytdlp_bin() {
  local local_bin

  local_bin="${HOME}/.local/bin/yt-dlp"
  if [[ -x "$local_bin" ]]; then
    YTDLP_BIN="$local_bin"
    return 0
  fi

  if command -v yt-dlp >/dev/null 2>&1; then
    YTDLP_BIN="$(command -v yt-dlp)"
    return 0
  fi

  return 1
}

select_js_runtime() {
  local candidate

  for candidate in deno node bun qjs quickjs; do
    if ! command -v "$candidate" >/dev/null 2>&1; then
      continue
    fi

    case "$candidate" in
      qjs)
        JS_RUNTIME_NAME="quickjs"
        ;;
      *)
        JS_RUNTIME_NAME="$candidate"
        ;;
    esac

    JS_RUNTIME_PATH="$(command -v "$candidate")"
    return 0
  done

  return 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url-file)
      URL_FILE="$2"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --report-file)
      REPORT_FILE="$2"
      shift 2
      ;;
    --update)
      UPDATE_ONLY=1
      shift
      ;;
    -h|--help)
      cat <<'EOF'
Usage: ./download.sh [--url-file FILE] [--output-dir DIR] [--report-file FILE] [--update]

Reads one URL per line from a text file and downloads videos with yt-dlp.
Blank lines and lines starting with # are ignored.
Default paths are resolved from the current working directory.
Writes a semicolon-separated report file with: URL;STATE;REASON
States:
  SUCCESS
  ERROR

--update tries to download only URLs not already marked as SUCCESS.
EOF
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if ! select_ytdlp_bin; then
  echo "Error: yt-dlp is not installed or not in PATH." >&2
  echo "Ubuntu/Debian: sudo apt install yt-dlp" >&2
  exit 1
fi

echo "Using yt-dlp: $YTDLP_BIN"
warn_if_old_ytdlp

if select_js_runtime; then
  echo "Using JS runtime: ${JS_RUNTIME_NAME} (${JS_RUNTIME_PATH})"
  if [[ "$JS_RUNTIME_NAME" == "deno" ]]; then
    YTDLP_ARGS+=(--js-runtimes "deno:${JS_RUNTIME_PATH}")
  else
    YTDLP_ARGS+=(--js-runtimes "${JS_RUNTIME_NAME}:${JS_RUNTIME_PATH}")
  fi
else
  echo "Warning: no supported JS runtime found for yt-dlp EJS." >&2
  echo "Warning: YouTube extraction may fail until you install Deno, Node, Bun, or QuickJS." >&2
fi

if [[ ! -f "$URL_FILE" ]]; then
  echo "Error: URL file not found: $URL_FILE" >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"

declare -a URLS=()
declare -A STATUS_MAP=()
declare -A REASON_MAP=()

if [[ -f "$REPORT_FILE" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    raw_url=""
    raw_state=""
    raw_reason=""

    if [[ "$line" == *';'* ]]; then
      IFS=';' read -r raw_url raw_state raw_reason <<< "$line"
    else
      IFS=$'\t' read -r raw_url raw_state raw_reason <<< "$line"
    fi

    raw_url="$(trim "$raw_url")"
    raw_state="$(trim "$raw_state")"
    raw_reason="$(trim "$raw_reason")"
    if [[ -z "$raw_url" ]]; then
      continue
    fi
    case "$raw_state" in
      downloaded)
        raw_state="$STATE_SUCCESS"
        ;;
      not_downloaded)
        raw_state="$STATE_ERROR"
        ;;
    esac
    STATUS_MAP["$raw_url"]="$raw_state"
    REASON_MAP["$raw_url"]="$raw_reason"
  done < "$REPORT_FILE"
fi

URLS=()
while IFS= read -r line || [[ -n "$line" ]]; do
  line="$(trim "$line")"
  if [[ -z "$line" || "${line:0:1}" == "#" ]]; then
    continue
  fi
  URLS+=("$line")
done < "$URL_FILE"

if [[ ${#URLS[@]} -eq 0 ]]; then
  echo "No URLs found in $URL_FILE"
  exit 0
fi

downloaded_count=0
failed_count=0
skipped_count=0
total_urls=${#URLS[@]}
already_downloaded_count=0
already_failed_count=0

for url in "${URLS[@]}"; do
  case "${STATUS_MAP[$url]:-}" in
    "$STATE_SUCCESS")
      already_downloaded_count=$((already_downloaded_count + 1))
      ;;
    "$STATE_ERROR")
      already_failed_count=$((already_failed_count + 1))
      ;;
  esac
done

echo "Processing ${#URLS[@]} video(s) into $OUTPUT_DIR"
echo "Total URLs: $total_urls"
echo "Already downloaded: $already_downloaded_count"
echo "Failed: $already_failed_count"
if [[ $UPDATE_ONLY -eq 1 ]]; then
  echo "Update mode: only URLs missing a SUCCESS status will be fetched"
fi

for url in "${URLS[@]}"; do
  host="$(extract_host "$url")"
  current_state="${STATUS_MAP[$url]:-}"
  if [[ $UPDATE_ONLY -eq 1 && "$current_state" == "$STATE_SUCCESS" ]]; then
    skipped_count=$((skipped_count + 1))
    echo "Skipping already successful: $url"
    continue
  fi

  if ! host_resolves "$host"; then
    echo "DNS resolution failed for host: $host" >&2
    echo "Check your network or DNS settings, then retry." >&2
    STATUS_MAP["$url"]="$STATE_ERROR"
    REASON_MAP["$url"]="dns_resolution_failed"
    write_report_snapshot
    failed_count=$((failed_count + 1))
    continue
  fi

  echo "Downloading: $url"
  download_log="$(mktemp)"
  if "$YTDLP_BIN" "${YTDLP_ARGS[@]}" --newline -o "${OUTPUT_DIR}/%(title)s [%(id)s].%(ext)s" "$url" 2> >(tee "$download_log" >&2); then
    STATUS_MAP["$url"]="$STATE_SUCCESS"
    REASON_MAP["$url"]=""
    write_report_snapshot
    downloaded_count=$((downloaded_count + 1))
  else
    STATUS_MAP["$url"]="$STATE_ERROR"
    REASON_MAP["$url"]="$(extract_failure_reason "$download_log")"
    write_report_snapshot
    failed_count=$((failed_count + 1))
  fi
  rm -f "$download_log"
done

echo "Report kept up to date in $REPORT_FILE"
echo "SUCCESS: $downloaded_count"
echo "ERROR: $failed_count"
echo "Skipped: $skipped_count"
