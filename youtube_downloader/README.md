# YouTube Downloader

Simple shell script that downloads YouTube videos from a URL list.

By default it uses the directory where you run the command from, not the directory where `download.sh` is stored.

## Files

- `download.sh` - reads URLs from a text file and downloads them with `yt-dlp`
- `urls.txt` - put one URL per line here
- `downloads/` - created automatically when you run the script
- `report.tsv` - created automatically with URL, state, and failure reason

## Requirements

- `yt-dlp`
- `ffmpeg` recommended for best format merging

The script warns if `yt-dlp --version` looks older than 180 days.
If `~/.local/bin/yt-dlp` exists, the script prefers it over `/usr/bin/yt-dlp`.
The script also auto-detects `deno`, `node`, `bun`, or `qjs` and passes the matching `--js-runtimes` setting to `yt-dlp`.

## Install

```bash
sudo apt install yt-dlp
```

## Usage

1. Add video links to `urls.txt`
2. Run:

```bash
./download.sh
```

Optional:

```bash
./download.sh --url-file my_urls.txt --output-dir my_downloads --report-file my_report.tsv
```

The report now uses `;` as the delimiter and writes:

```text
URL;STATE;REASON
```

For successful downloads the reason field is empty. For failed downloads it stores the DNS failure or the last `yt-dlp` error line.

States:

- `SUCCESS`
- `ERROR`

Update mode downloads only URLs that are not already marked as `SUCCESS` in the report:

```bash
./download.sh --update
```
