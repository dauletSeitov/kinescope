# Scrape Content From YouTube

This guide explains how to collect video URLs from a YouTube channel page in Google Chrome and then download them with the scripts in this folder.

## What You Need

- Google Chrome
- A YouTube channel page with a list of videos
- This folder:
  `youtube_downloader/`

## Step 1: Open the YouTube Channel Page

Open the channel page in Chrome.

Good examples:

- `Videos` tab of a channel
- `Streams` tab
- `Shorts` tab

If the page loads items while you scroll, you must scroll down until all videos you want are visible in the page.

## Step 2: Open Chrome DevTools

Open DevTools with one of these:

- `F12`
- `Ctrl+Shift+I`

Then open the `Console` tab.

## Step 3: Auto-Scroll the Page

Paste this into the Console to keep scrolling:

```js
const timer = setInterval(() => {
  window.scrollBy({ top: 1000, behavior: 'smooth' });
}, 1000);
```

Let it run until enough videos are loaded.

To stop scrolling, run:

```js
clearInterval(timer);
```

## Step 4: Extract the Video URLs

Paste this into the Console:

```js
const text = [...new Set(
  Array.from(document.getElementsByTagName('yt-lockup-view-model'))
    .flatMap(el => Array.from(el.getElementsByTagName('a')))
    .map(a => a.getAttribute('href'))
    .filter(Boolean)
    .map(href => new URL(href, location.origin))
    .filter(u => u.pathname === '/watch' && u.searchParams.get('v'))
    .map(u => `${u.origin}${u.pathname}?v=${u.searchParams.get('v')}`)
)].join('\n');

copy(text);
```

What this does:

- gets links from `yt-lockup-view-model`
- keeps only YouTube watch URLs
- removes extra query parameters and keeps only the video ID
- safely resolves relative URLs like `/watch?v=...`
- removes duplicates
- joins them into one string with one URL per line
- copies the result to the clipboard

## Step 5: Save the URLs Into `urls.txt`

Open this file from the project root:

`youtube_downloader/test/urls.txt`

Replace its contents with the copied URLs and save the file.

The file must contain:

- one URL per line
- no extra text
- no numbering

Example:

```text
https://www.youtube.com/watch?v=abc123
https://www.youtube.com/watch?v=def456
https://www.youtube.com/watch?v=ghi789
```

## Step 6: Run the Downloader

From the `youtube_downloader` directory, run:

```bash
./download.sh --url-file test/urls.txt --output-dir test/downloads --report-file test/report.tsv
```

This will:

- read URLs from `test/urls.txt`
- download files into `test/downloads`
- write status into `test/report.tsv`

## Step 7: Understand the Console Output

Before downloading starts, the script prints:

- total URLs in the input file
- how many are already marked as `SUCCESS`
- how many are already marked as `ERROR`

During the run it will also print:

- each URL being downloaded
- any DNS or `yt-dlp` errors
- final totals for `SUCCESS`, `ERROR`, and skipped

## Step 8: Understand `report.tsv`

The report file is:

`youtube_downloader/test/report.tsv`

It uses this format:

```text
URL;STATE;REASON
```

Examples:

```text
https://www.youtube.com/watch?v=abc123;SUCCESS;
https://www.youtube.com/watch?v=def456;ERROR;dns_resolution_failed
https://www.youtube.com/watch?v=ghi789;ERROR;Video unavailable
```

Meaning:

- `SUCCESS` means the video was downloaded successfully
- `ERROR` means the download failed
- `REASON` explains why it failed

## Step 9: Retry Only Missing Videos

If you want to retry only videos that are not already marked as `SUCCESS`, run:

```bash
./download.sh --url-file test/urls.txt --output-dir test/downloads --report-file test/report.tsv --update
```

How `--update` works:

- URLs marked `SUCCESS` in `test/report.tsv` are skipped
- URLs marked `ERROR` are retried
- URLs missing from the report are downloaded

## Notes

- YouTube changes page structure from time to time. If the console snippet stops working, inspect the page again and update the selector.
- If a channel page keeps loading more items, you must scroll far enough before copying URLs.
- If downloads fail for many videos, update `yt-dlp` first.
