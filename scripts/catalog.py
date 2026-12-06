#!/usr/bin/env python3
"""Refresh the independent app's catalog from public links and Apple pages."""
import argparse
import concurrent.futures as cf
import datetime as dt
import hashlib
import html
import json
import re
import sqlite3
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEED = "https://raw.githubusercontent.com/pluwen/awesome-testflight-link/master/README.md"
SUPPLEMENT = "https://raw.githubusercontent.com/manhnh97/testflighty/master/data-available-beta-apps.md"
SUPPLEMENT_LIMIT = 700
APPLE = "https://testflight.apple.com/join/"
OUT = ROOT / "RadarBeta/Catalog.json"
CURATED = ROOT / "scripts/curated-betas.json"
RULES = {
    "gaming": r"game|racing|tower defense|chariot|zombies|idle dwarf|clone hero|rythm runner|rhythm runner|bulletide|folium|devastro|香肠派对|chess|puzzle|rogue|pinball|emulator|mahjong|solitaire|sudoku|pokemon|rpg|arcade|tycoon|scratch arena",
    "ai": r"\bai\b|assistant|\bgpt\b|llm|gemini|copilot|chatgpt|perplexity|ollama|claude",
    "tools": r"vpn|brave beta|microsoft edge|opera gx|tailscale|unifi|firewalla|tp-link|fr(itz|itz!)|potatso|windows app|clock|timer|输入法|password|authenticator|keyboard|shortcut|files|storage|clipboard|qr code|scanner|browser|security|adguard|duckduck|dictionary|translator|alarm|terminal",
    "productivity": r"planner|writing app|jira|tally|quick counter|parcel|pdf viewer|待办|notes?|calendar|task|to.do|reminder|focus|pomodoro|habit|journal|notion|todoist|anylist|things|agenda|planning|markdown|document|office|email|airmail|mailbox|workspace",
    "photo": r"infltr|视频|抖音|photo|camera|image|pixel|video|lightroom|snapseed|wallpaper|lens|photography|film|davinci|capture|illustrat|draw|edit",
    "audio": r"kodi|plex|jellyfin|twitch|bili|itunes|音乐|播放器|电台|podcast|music|radio|audio|sound|player|playlist|spotify|shazam|tuner|mixer|headphone|metronome|listen",
    "social": r"slack|groupme|element classic|pingroom|微博|social|messag|mastodon|bluesky|reddit|discord|telegram|signal|whatsapp|friend|threads|community|microblog|\bchat\b|twitter|fedi",
    "health": r"oura|pickleball|race yourself|fitness|workout|weight|sleep|meditat|health|hydration|breathe|yoga|nutrition|calori|gym|running|step count|athlet",
    "travel": r"transport|packing list|car share|trackmytour|天气|maps?|travel|flight|transit|trains?|rail|weather|hiking|navigation|trip|flighty|citymapper|cycling|camping",
    "finance": r"debt|revolut|ledger|iou|股票|金融|支付|budget|expense|bank|finance|money|crypto|stock|invest|wallet|currency|bitcoin|portfolio",
    "developer": r"cloudflare|wordpress|ish arm64|开发者|github|developer|code editor|ssh|terminal|programming|swift|json|\bapi\b|gitlab|docker|http|python|javascript|scripting|\bgit\b",
    "education": r"learn|language|flashcard|university|study|math|quiz|anki|dictionary|translate|education|astronomy|science|classroom",
    "reading": r"wikipedia|nachrichten|小说|阅读|新闻|read(er|ing)?\b|books?|news|rss|feed|kindle|magazine|article|manga|comics|literature",
    "lifestyle": r"plant identifier|lifx|vesync|real estate|walmart|shopping|淘|超市|recipe|cook|meal|shopping|grocery|food|coffee|restaurant|smart home|homekit|garden|fridge|kitchen|fashion|family|shop|pet"
}

def get(url):
    request = urllib.request.Request(url, headers={"User-Agent": "RadarBetaCatalog/1.0"})
    with urllib.request.urlopen(request, timeout=9) as result:
        if result.geturl().split("/")[2] != url.split("/")[2]:
            raise ValueError("Unexpected redirect")
        return result.read().decode("utf-8", "replace")

def get_directory(url):
    for attempt in range(3):
        try:
            return get(url)
        except (OSError, ValueError):
            if attempt == 2:
                raise
            time.sleep(2 * (attempt + 1))


def plain(value):
    """Treat invitation contents as data; return normalized plain text only."""
    value = re.sub(r"<[^>]*>", " ", value)
    value = html.unescape(value)
    value = re.sub(r"[<>\u202a-\u202e\u2066-\u2069]", "", value)
    return " ".join(value.split())


def trusted_icon(value):
    try:
        url = urllib.parse.urlsplit(value)
        return (url.scheme == "https" and url.netloc.endswith(".mzstatic.com")
                and url.hostname == url.netloc
                and url.path.startswith("/image/") and not url.query and not url.fragment)
    except ValueError:
        return False


# Public invitations can still contain demo accounts, contact details or
# credentials supplied by a developer. Never republish that text.
PRIVATE_TEXT = re.compile(
    r"https?://|www\.|\.(?:com|org|net|io|app|dev|de|cn|ru|co)\b"
    r"|@|(?:\+?[0-9][ ().–—-]*){5,}|[0-9]{4,}|[\w\u0080-\uffff]{34,}"
    r"|password|passcode|passphrase|passkey|credential|secret|\botp\b|one[ -]time"
    r"|verification|auth(?:entication|enticator)?\s+code|pin code|log[ -]?in|sign[ -]?in"
    r"|account name|test account|demo account|username|api[ _-]?key|token|keychain"
    r"|contact|e[ -]?mail|phone number|mobile number|street|address|customer service|feedback|support"
    r"|验证码|密码|联系方式|电话号码|암호|コード|парол[ья]|телефон|senha|mot de passe",
    re.I,
)

def is_publishable_summary(text):
    return 25 < len(text) <= 236 and not PRIVATE_TEXT.search(text)

def check(item):
    code, label = item
    for attempt in range(2):
        try:
            page = get(APPLE + code)
            break
        except urllib.error.HTTPError as error:
            if error.code == 429:
                # Honor Apple throttling instead of immediately trying the link again.
                delay = error.headers.get("Retry-After", "")
                time.sleep(min(60, int(delay)) if delay.isdigit() else 15)
                return None
            if error.code not in (408, 500, 502, 503, 504) or attempt == 1:
                return None
        except (OSError, ValueError):
            if attempt == 1:
                return None
    return parse_invitation(code, label, page)


def parse_invitation(code, label, page):
    match = re.search(r"<title>\s*Join the (.+?) beta\s*[-–]\s*TestFlight\s*[-–]\s*Apple\s*</title>", page, re.I | re.S)
    platform = re.search(r'<meta property="og:description" content="([^"]*)"', page, re.I)
    if not match or not platform or not re.search(r"\biOS\b|\biPhone\b", platform[1], re.I):
        return None
    direct = "itms-beta://testflight.apple.com/join/" + code
    if not re.search(r'<a\b[^>]*href=["\']' + re.escape(direct) + r'["\']', page, re.I):
        return None
    title = plain(match[1])
    if not title or len(title) > 160:
        return None
    # The second step is the actual app in Apple’s markup. Do not copy
    # instructions from Step 1 or the general TestFlight help section.
    app_step = page.split('class="gradient-column app-gradient"', 1)
    app_html = app_step[1].split("</section>", 1)[0] if len(app_step) == 2 else ""
    desc = re.search(r'<p class="step3">(.*?)</p>', app_html, re.S)
    summary = plain(desc[1]) if desc else ""
    tags = [key for key, pattern in RULES.items() if re.search(pattern, label + " " + title, re.I)]
    if not tags and summary:
        tags = [key for key, pattern in RULES.items() if re.search(pattern, summary[:450], re.I)][:3]

    item = dict(id=code, name=title, categories=tags or ["other"])
    # The visible app icon on the invitation, not the wide social preview.
    icon = re.search(r'background-image:\s*url\((https://[^\s)<>]+)\)', app_html, re.I)
    if icon:
        icon_url = html.unescape(icon[1].strip("\"'"))
        if trusted_icon(icon_url):
            item["iconURL"] = icon_url
    if len(summary) > 25 and not re.fullmatch(
        r"(?:welcome to|thank you for|thanks for|please help us|testflight|join|test)\b[^.!?]*[.!?]?",
        summary, re.I
    ):
        # Display an excerpt rather than importing a full marketing description.
        excerpt = summary[:235].rsplit(" ", 1)[0] + "…" if len(summary) > 235 else summary
        if is_publishable_summary(summary[:235]) and is_publishable_summary(excerpt):
            item["summary"] = excerpt
    return item


def verify(data):
    entries = data["entries"]
    assert dt.date.fromisoformat(data["checkedAt"])
    assert len(entries) >= 20
    assert all(
        (not x.get("archived") and "archiveRevision" not in x)
        or (x.get("archived") is True and re.fullmatch(r"[a-f0-9]{40}", x.get("archiveRevision", ""))
            and not any(key in x for key in ("iconURL", "summary", "releaseNotes")))
        for x in entries
    )
    assert len({x["id"] for x in entries}) == len(entries)
    assert all(re.fullmatch(r"[a-zA-Z0-9]{8}", x["id"]) and x["name"] and x["categories"] and set(x["categories"]) <= set(RULES) | {"other", "agents"} for x in entries)
    assert len({t for x in entries for t in x["categories"]}) >= 8
    assert all(trusted_icon(x["iconURL"]) for x in entries if "iconURL" in x)
    assert all(is_publishable_summary(x["summary"]) and not re.search(r"[<>]", x["summary"]) for x in entries if "summary" in x)
    icons = sum("iconURL" in x for x in entries)
    descriptions = sum("summary" in x for x in entries)
    archived = sum(x.get("archived") is True for x in entries)
    print(f"{len(entries)} validated catalog records ({archived} archived, {icons} official icons, {descriptions} developer excerpts)")

def append_curated(existing):
    items = json.loads(CURATED.read_text())
    known = {item["id"] for item in existing}
    names = {item["name"].casefold() for item in existing}
    additions = []
    def lookup(candidate):
        code, (expected, topic, description) = candidate
        if code in known:
            return None
        item = check((code, expected))
        if not item or expected.casefold() not in item["name"].casefold():
            print(f"Skipped {code}: {expected} did not have a matching public iPhone invitation")
            return None
        item["categories"] = [topic, "ai"] if topic == "agents" else [topic]
        item["summary"] = description
        return item
    with cf.ThreadPoolExecutor(max_workers=8) as pool:
        for item in pool.map(lookup, items.items()):
            if item is not None and item["name"].casefold() not in names:
                additions.append(item)
                names.add(item["name"].casefold())
    return additions


def write_catalog(entries):
    data = {"checkedAt": dt.datetime.now(dt.timezone.utc).date().isoformat(),
            "entries": sorted(entries, key=lambda x: (x["name"].casefold(), x["id"]))}
    verify(data)
    tmp = OUT.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    tmp.replace(OUT)


def invitation_candidates(all_supplement=False):
    ios = get_directory(SEED).split("## iOS App List", 1)[1].split("## iPadOS App List", 1)[0]
    rows = re.findall(
        r"^\|\s*([^|]+?)\s*\|[^|]*https://testflight\.apple\.com/join/([a-zA-Z0-9]{8})[^|]*\|\s*([YFN])\s*\|",
        ios, re.M,
    )
    candidates = {code: name for name, code, status in rows if status != "N"}
    archived = {code: name for name, code, status in rows if status == "N"}
    extra = {}
    for label, code in re.findall(
        r"^\|\s*([^|]+?)<br\s*/?>https://testflight\.apple\.com/join/([A-Za-z0-9]{8})\s*\|",
        get_directory(SUPPLEMENT), re.M,
    ):
        if code not in candidates:
            extra[code] = label
    ordered = sorted(extra, key=lambda value: hashlib.sha256(value.encode()).digest())
    if not all_supplement:
        ordered = ordered[:SUPPLEMENT_LIMIT]
    return candidates | {code: extra[code] for code in ordered} | archived


def expand(existing, target=None):
    known = {item["id"] for item in existing}
    names = {item["name"].casefold() for item in existing}
    candidates = [(code, label) for code, label in invitation_candidates(target is not None).items() if code not in known]
    print(f"{len(candidates)} candidate links; verifying public Apple invitation pages", flush=True)
    retained = existing.copy()
    # Process bounded batches and stop when the requested size is reached,
    # rather than making thousands of unnecessary requests to TestFlight.
    with cf.ThreadPoolExecutor(max_workers=12) as pool:
        for start in range(0, len(candidates), 72):
            if target is not None and len(retained) >= target:
                break
            batch = candidates[start:start + 72]
            for item in pool.map(check, batch):
                if item and item["name"].casefold() not in names:
                    retained.append(item)
                    names.add(item["name"].casefold())
            print(f"Checked {start + len(batch)}/{len(candidates)} pages; catalog at {len(retained)}", flush=True)
            if len(retained) != len(existing):
                write_catalog(retained)
    return retained


def archive_ios(existing, repo, target=None):
    """Use only the explicitly labeled iOS section of the MIT upstream."""
    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args], text=True)
    origin = git("remote", "get-url", "origin").strip().rstrip("/")
    if origin not in ("https://github.com/pluwen/awesome-testflight-link.git",
                      "https://github.com/pluwen/awesome-testflight-link"):
        raise ValueError("archive source must be a clone of the attributed Awesome TestFlight App List")
    revisions = {}
    for line in git("log", "--format=%H %cs", "--", "README.md").splitlines():
        sha, date = line.split()
        revisions.setdefault(date[:7], sha)
    ids = {x["id"] for x in existing}
    names = {x["name"].casefold() for x in existing}
    archive = []
    def add(raw_name, code, sha, gaming=False):
        if not raw_name or not code or not re.fullmatch(r"[A-Za-z0-9]{8}", code):
            return
        name = plain(re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", raw_name)).strip("*")
        if code in ids or name.casefold() in names or not 1 <= len(name) <= 160 or re.search(r"https?://|@", name):
            return
        tags = [key for key, pattern in RULES.items() if re.search(pattern, name, re.I)]
        if gaming and "gaming" not in tags:
            tags.append("gaming")
        archive.append(dict(id=code, name=name, categories=tags or ["other"], archived=True, archiveRevision=sha))
        ids.add(code)
        names.add(name.casefold())
    def reached():
        return target is not None and len(existing) + len(archive) >= target
    for sha in revisions.values():
        readme = git("show", sha + ":README.md")
        start = re.search(r"^## iOS App List\s*$", readme, re.M | re.I)
        if not start:
            continue
        body = re.split(r"^#{1,3} .*?(?:iPadOS App List|macOS App List|tvOS App List|visionOS App List|Signup App List).*?$",
                        readme[start.end():], maxsplit=1, flags=re.M | re.I)[0]
        for raw_name, code in re.findall(
            r"^\|\s*([^|]+?)\s*\|[^|]*https://testflight\.apple\.com/join/([A-Za-z0-9]{8})[^|]*\|",
            body, re.M,
        ):
            add(raw_name, code, sha)
            if reached():
                return existing + archive

    # The upstream project used an SQLite catalog before links.json.
    # Read only its explicit iOS tables (never macOS or uncategorized rows).
    database_path = "db/sqlite3.db"
    db_revisions = git("log", "--format=%H", "--", database_path).splitlines()
    seen_blobs = set()
    with subprocess.Popen(["git", "-C", str(repo), "cat-file", "--batch"],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        for sha in db_revisions:
            proc.stdin.write(f"{sha}:{database_path}\n".encode())
            proc.stdin.flush()
            header = proc.stdout.readline().split()
            if len(header) != 3 or header[1] != b"blob":
                continue
            blob, _, size = header
            payload = proc.stdout.read(int(size))
            proc.stdout.read(1)  # git cat-file record separator
            if blob in seen_blobs:
                continue
            seen_blobs.add(blob)
            with sqlite3.connect(":memory:") as db:
                db.deserialize(payload)
                tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
                for table in ("ios", "ios_game"):
                    if table not in tables:
                        continue
                    for name, code in db.execute(f"SELECT app_name, testflight_link FROM {table}"):
                        add(name, code, sha, gaming=table == "ios_game")
                        if reached():
                            proc.stdin.close()
                            return existing + archive
        proc.stdin.close()
    return existing + archive


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="validate the bundled catalog offline")
    mode.add_argument("--append-curated", action="store_true", help="add only missing curated invitations")
    mode.add_argument("--target-count", type=int, help="expand until at least this many invitations are listed")
    mode.add_argument("--append-archive", type=Path, help="add historical iOS links from the attributed upstream git clone")
    args = parser.parse_args()
    if args.check:
        verify(json.loads(OUT.read_text()))
        sys.exit()
    existing = json.loads(OUT.read_text())["entries"] if OUT.exists() else []
    if args.append_archive:
        write_catalog(archive_ios(existing, args.append_archive, 1501))
        sys.exit()
    additions = append_curated(existing)
    print(f"Added {len(additions)} curated invitations", flush=True)
    entries = existing + additions
    if not args.append_curated and (args.target_count is None or len(entries) < args.target_count):
        entries = expand(entries, args.target_count)
    write_catalog(entries)
    if args.target_count is not None and len(entries) < args.target_count:
        sys.exit(f"Reached only {len(entries)} validated invitations of {args.target_count} requested")
