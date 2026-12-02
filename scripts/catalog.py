#!/usr/bin/env python3
"""Refresh the independent app's catalog from public links and Apple pages."""
import concurrent.futures as cf
import datetime as dt
import html
import json
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SEED = "https://raw.githubusercontent.com/pluwen/awesome-testflight-link/master/README.md"
APPLE = "https://testflight.apple.com/join/"
OUT = ROOT / "RadarBeta/Catalog.json"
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

def check(item):
    code, label = item
    for attempt in range(2):
        try:
            page = get(APPLE + code)
            break
        except Exception:
            if attempt == 1: return None
    match = re.search(r"<title>\s*Join the (.+?) beta\s*[-–]\s*TestFlight\s*[-–]\s*Apple\s*</title>", page, re.I | re.S)
    if not match or "itms-beta://testflight.apple.com/join/" + code not in page:
        return None
    title = html.unescape(match[1]).strip()
    if not title or len(title) > 160:
        return None
    tags = [key for key, pattern in RULES.items() if re.search(pattern, label + " " + title, re.I)]
    if not tags:
        descriptions = re.findall(r'<p class="step3">(.*?)</p>', page, re.S)
        if len(descriptions) >= 2:
            summary = html.unescape(re.sub(r"<[^>]*>", " ", descriptions[1])).strip()[:450]
            tags = [key for key, pattern in RULES.items() if re.search(pattern, summary, re.I)][:3]
    return dict(id=code, name=title, categories=tags or ["other"])

def verify(data):
    entries = data["entries"]
    assert dt.date.fromisoformat(data["checkedAt"])
    assert len(entries) >= 20
    assert len({x["id"] for x in entries}) == len(entries)
    assert all(re.fullmatch(r"[a-zA-Z0-9]{8}", x["id"]) and x["name"] and x["categories"] and set(x["categories"]) <= set(RULES) | {"other"} for x in entries)
    assert len({t for x in entries for t in x["categories"]}) >= 8
    print(f"{len(entries)} validated catalog records")

if __name__ == "__main__":
    if "--check" in sys.argv:
        verify(json.loads(OUT.read_text()))
        sys.exit()
    ios = get(SEED).split("## iOS App List", 1)[1].split("## iPadOS App List", 1)[0]
    rows = re.findall(r"^\|\s*([^|]+?)\s*\|[^|]*https://testflight\.apple\.com/join/([a-zA-Z0-9]{8})[^|]*\|\s*Y\s*\|", ios, re.M)
    candidates = {code: name for name, code in rows}
    print(f"Checking {len(candidates)} Apple invitation pages", flush=True)
    with cf.ThreadPoolExecutor(max_workers=10) as pool:
        results = list(pool.map(check, candidates.items()))
    apps = sorted((x for x in results if x), key=lambda x: x["name"].casefold())
    data = {"checkedAt": dt.datetime.now(dt.timezone.utc).date().isoformat(), "entries": apps}
    verify(data)
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
