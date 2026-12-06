#!/usr/bin/env python3
"""Sample public Apple invitations; record observations, not guessed change times."""
import argparse
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from datetime import datetime, timezone
from html import unescape
import json
from pathlib import Path
import re
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener

CODE = re.compile(r"[A-Za-z0-9]{8}")
SECTION = re.compile(r'<section\s+class="section-header"[^>]*>(.*?)</section\s*>', re.I | re.S)
STATUS = re.compile(r'<div\s+class="beta-status"[^>]*>\s*(?:<div\b[^>]*>\s*</div>\s*)?<span[^>]*>([^<]*)</span>', re.I)
MAX_PAGE = 512_000
MAX_HISTORY = 24
ROOT = "https://testflight.apple.com/join/"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def parse_page(page, code):
    if not CODE.fullmatch(code):
        return None
    section = SECTION.search(page)
    marker = STATUS.search(section[1]) if section else None
    if not marker:
        return None
    value = " ".join(unescape(marker[1]).replace("’", "'").casefold().split())
    if "this beta is full" in value:
        return "full"
    if "isn't accepting any new testers" in value or "is not accepting any new testers" in value:
        return "closed"
    if "to join the " not in value or "open the link" not in value:
        return None
    href = r"""<a\b[^>]*\bhref\s*=\s*["']itms-beta://testflight\.apple\.com/join/(?P<code>[A-Za-z0-9]{8})["'][^>]*>\s*View in TestFlight\s*</a\s*>"""
    action = re.search(href, section[1], re.I)
    return "open" if action and action["code"] == code else None


def check(code):
    url = ROOT + code
    request = Request(url, headers={"Accept": "text/html", "Accept-Language": "en-US,en;q=0.9"})
    try:
        with build_opener(NoRedirect()).open(request, timeout=9) as response:
            if response.status != 200 or response.url != url or response.headers.get_content_type() != "text/html":
                return None, False
            data = response.read(MAX_PAGE + 1)
            if len(data) > MAX_PAGE:
                return None, False
            return parse_page(data.decode("utf-8"), code), False
    except HTTPError as exc:
        # Never try alternate hosts or retry around a refusal/rate limit.
        return None, exc.code in {403, 429, 503}
    except (OSError, URLError, UnicodeError):
        return None, False


def record(previous, status, checked_at):
    if status not in {"open", "full", "closed"}:
        return previous
    row = dict(previous or {})
    events = row.get("history", [])
    if row.get("status") != status:
        event = {"status": status, "observedAt": checked_at}
        if row.get("checkedAt"):
            event["previousCheckedAt"] = row["checkedAt"]
        row["history"] = ([event] + events)[:MAX_HISTORY]
    row["status"] = status
    row["checkedAt"] = checked_at
    if status == "open":
        row["lastOpenAt"] = checked_at
    else:
        row["lastNotOpenAt"] = checked_at
        row["lastFullAt" if status == "full" else "lastClosedAt"] = checked_at
    return row


def run(codes, old, output, rate, deadline):
    catalog_codes = set(codes)
    entries = {code: row for code, row in old.get("entries", {}).items() if code in catalog_codes}
    cursor = old.get("cursor")
    if cursor in codes:
        index = codes.index(cursor) + 1
        codes = codes[index:] + codes[:index]
    cursor = None
    stop = False
    seen = 0
    attempted = 0
    pending = {}
    iterator = iter(codes)
    next_poll = time.monotonic()
    stop_at = next_poll + deadline
    with ThreadPoolExecutor(max_workers=4) as pool:
        while pending or not stop:
            tick = time.monotonic()
            if tick >= stop_at:
                stop = True
            if not stop and len(pending) < 4 and tick >= next_poll:
                code = next(iterator, None)
                if code is None:
                    stop = True
                else:
                    cursor = code
                    pending[pool.submit(check, code)] = code
                    attempted += 1
                    next_poll = tick + 1 / rate
            if not pending:
                if not stop:
                    time.sleep(max(0, next_poll - time.monotonic()))
                continue
            timeout = None if stop or len(pending) == 4 else max(0, next_poll - time.monotonic())
            done, _ = wait(pending, timeout=timeout, return_when=FIRST_COMPLETED)
            for future in done:
                code = pending.pop(future)
                status, halt = future.result()
                if halt:
                    stop = True
                if status:
                    entries[code] = record(entries.get(code), status, now())
                    seen += 1
    print(f"Checked {attempted}/{len(codes)}; {seen} determinate; {len(entries)} historical entries.")
    if seen == 0:
        print("No determinate readings. Leaving prior snapshot intact.", file=sys.stderr)
        return
    snapshot = {"schemaVersion": 1, "generatedAt": now(), "cursor": cursor, "entries": entries}
    output.write_text(json.dumps(snapshot, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=Path("RadarBeta/Catalog.json"))
    parser.add_argument("--snapshot", type=Path, required=True)
    parser.add_argument("--limit", type=int, help="Local smoke test only: use a separate snapshot file.")
    parser.add_argument("--rate", type=float, default=2, choices=[0.5, 1, 2])
    parser.add_argument("--deadline", type=int, default=1_200)
    args = parser.parse_args()
    codes = sorted({entry["id"] for entry in json.loads(args.catalog.read_text())["entries"]
                    if CODE.fullmatch(entry["id"])})
    if args.limit is not None:
        if args.limit < 1:
            parser.error("--limit must be positive")
        codes = codes[:args.limit]
    old = json.loads(args.snapshot.read_text()) if args.snapshot.exists() else {}
    if old and (old.get("schemaVersion") != 1 or not isinstance(old.get("entries"), dict)):
        parser.error("Unrecognized snapshot schema; refusing to overwrite")
    if not codes:
        parser.error("Catalog contains no valid codes")
    run(codes, old, args.snapshot, args.rate, args.deadline)


if __name__ == "__main__":
    main()
