#!/usr/bin/env python3
"""Refresh the independent app's catalog from public links and Apple pages."""
import concurrent.futures as cf
import datetime as dt
import hashlib
import html
import json
import re
import sys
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
            if error.code not in (408, 429, 500, 502, 503, 504) or attempt == 1:
                return None
        except (OSError, ValueError):
            if attempt == 1:
                return None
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
    assert len({x["id"] for x in entries}) == len(entries)
    assert all(re.fullmatch(r"[a-zA-Z0-9]{8}", x["id"]) and x["name"] and x["categories"] and set(x["categories"]) <= set(RULES) | {"other", "agents"} for x in entries)
    assert len({t for x in entries for t in x["categories"]}) >= 8
    assert all(trusted_icon(x["iconURL"]) for x in entries if "iconURL" in x)
    assert all(is_publishable_summary(x["summary"]) and not re.search(r"[<>]", x["summary"]) for x in entries if "summary" in x)
    icons = sum("iconURL" in x for x in entries)
    descriptions = sum("summary" in x for x in entries)
    print(f"{len(entries)} validated catalog records ({icons} official icons, {descriptions} developer excerpts)")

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
            print(f"Skipped {code}: {expected} did not have a matching open iPhone invitation")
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
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    if "--check" in sys.argv:
        verify(json.loads(OUT.read_text()))
        sys.exit()
    existing = json.loads(OUT.read_text())["entries"] if OUT.exists() else []
    additions = append_curated(existing)
    print(f"Added {len(additions)} curated invitations", flush=True)
    for item in additions:
        print(f'{item["categories"][0]}: {item["name"]} ({item["id"]})', flush=True)
    if "--append-curated" in sys.argv:
        write_catalog(existing + additions)
        sys.exit()
    ios = get(SEED).split("## iOS App List", 1)[1].split("## iPadOS App List", 1)[0]
    rows = re.findall(r"^\|\s*([^|]+?)\s*\|[^|]*https://testflight\.apple\.com/join/([a-zA-Z0-9]{8})[^|]*\|\s*[YFN]\s*\|", ios, re.M)
    candidates = {code: name for name, code in rows}
    extra = {}
    for label, code in re.findall(
        r"^\|\s*([^|]+?)<br\s*/?>https://testflight\.apple\.com/join/([A-Za-z0-9]{8})\s*\|",
        get(SUPPLEMENT), re.M,
    ):
        if code not in candidates:
            extra[code] = label
    # A stable sample across app names, rather than overloading the public
    # service by rechecking thousands of historic links every refresh.
    for code in sorted(extra, key=lambda value: hashlib.sha256(value.encode()).digest())[:SUPPLEMENT_LIMIT]:
        candidates[code] = extra[code]
    retained = existing + additions
    known = {item["id"] for item in retained}
    candidates = {code: label for code, label in candidates.items() if code not in known}
    print(f"Checking {len(candidates)} new Apple invitation pages", flush=True)
    results = []
    with cf.ThreadPoolExecutor(max_workers=16) as pool:
        pending = [pool.submit(check, item) for item in candidates.items()]
        for count, future in enumerate(cf.as_completed(pending), 1):
            item = future.result()
            if item:
                results.append(item)
            if count % 200 == 0:
                print(f"Checked {count}/{len(pending)} pages; kept {len(results)}", flush=True)
    write_catalog(retained + results)
