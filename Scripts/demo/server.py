#!/usr/bin/env python3
"""A stand-in Plex server for pictures of the app: open films on 127.0.0.1, invented progress.

    Scripts/demo/server.py [port]        (32499; media from build.noindex/demo, see fetch.py)
    Mezzanine (Debug) … -DemoServer http://127.0.0.1:32499

It answers what PlexServerClient and PlexDiscover read. Writes are answered and dropped.
"""
import json, re, subprocess, sys, time
from functools import lru_cache
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlsplit

here = Path(__file__).resolve().parent
media = here.parent.parent / "build.noindex" / "demo"
library = json.loads((here / "library.json").read_text())
state = library["state"]
titles = {t["id"]: t for t in library["titles"]}
colours = json.loads((media / "art" / "colours.json").read_text()) if (media / "art" / "colours.json").exists() else {}
MACHINE = "d3m0" * 10
NOW = int(time.time())
DAY = 86400
key = {id: 101 + n for n, id in enumerate(titles)}
SEASON = 190
by_key = {v: k for k, v in key.items()}
offsets = dict((id, s) for id, s in state["continue"])
order = [id for id, _ in state["continue"]]

def film(id): return next((media / "films").glob(f"{id}.m??"), None)

# Music: the scores of four of the films (fetch.py puts them in music/<album>/NN.ext). Keys: artists 400+,
# albums 420+, songs 500+, playlists 600+. Plays, ratings and playlists are invented (library.json).
music = library["music"]; mstate = music["state"]
artists = {a["id"]: a for a in music["artists"]}
albums = {a["id"]: a for a in music["albums"]}
akey = {id: 400 + n for n, id in enumerate(artists)}
bkey = {id: 420 + n for n, id in enumerate(albums)}
songs = {}  # key -> (album id, index, file)
for id in albums:
    folder = media / "music" / id
    for n, f in enumerate(sorted(folder.iterdir()) if folder.exists() else [], 1):
        if not f.name.startswith("."): songs[500 + len(songs)] = (id, n, f)
skey = {(a, n): k for k, (a, n, _) in songs.items()}
by_music = {**{v: ("artist", k) for k, v in akey.items()}, **{v: ("album", k) for k, v in bkey.items()}, **{k: ("track", k) for k in songs}}
PLAYLIST = 600
MIME = {"flac": "audio/flac", "ogg": "audio/ogg", "mp3": "audio/mpeg", "aif": "audio/aiff", "aiff": "audio/aiff"}

@lru_cache(None)
def probe(id):
    f = film(id)
    if not f: return None
    return json.loads(subprocess.run(["ffprobe", "-v", "quiet", "-print_format", "json", "-show_streams", "-show_format", f],
                                     capture_output=True, text=True).stdout)

LANGS = {"eng": "English", "ger": "German", "deu": "German", "spa": "Spanish", "fre": "French", "fra": "French", "ita": "Italian", "dut": "Dutch", "nld": "Dutch",
         "pol": "Polish", "por": "Portuguese", "rus": "Russian", "vie": "Vietnamese"}
def stream_rows(id, k):
    p = probe(id)
    streams = p["streams"] if p else [{"codec_type": "video", "codec_name": "h264", "width": 1920, "height": 818, "index": 0},
                                      {"codec_type": "audio", "codec_name": "aac", "channels": 2, "index": 1, "tags": {"language": "eng"}}]
    rows, seen = [], set()
    for n, s in enumerate(streams):
        kind = {"video": 1, "audio": 2, "subtitle": 3}.get(s["codec_type"])
        if not kind or s.get("disposition", {}).get("attached_pic"): continue
        code = s.get("tags", {}).get("language", "eng"); lang = LANGS.get(code, code)
        codec = {"subrip": "srt", "hdmv_pgs_subtitle": "pgs"}.get(s["codec_name"], s["codec_name"])
        row = {"id": k * 100 + n, "streamType": kind, "codec": codec, "index": s["index"], "default": kind not in seen and kind < 3}
        if kind == 1: row.update(width=s["width"], height=s["height"], bitDepth=8, frameRate=24, displayTitle="1080p", extendedDisplayTitle=f"1080p ({codec.upper()})")
        if kind == 2:
            ch = int(s.get("channels", 2)); layout = {6: "5.1", 2: "Stereo"}.get(ch, str(ch))
            row.update(channels=ch, language=lang, languageCode=code, languageTag=code[:2], selected=kind not in seen,
                       displayTitle=f"{lang} ({codec.upper()} {layout})", extendedDisplayTitle=f"{lang} ({codec.upper()} {layout})")
        if kind == 3: row.update(language=lang, languageCode=code, languageTag=code[:2], displayTitle=f"{lang} ({codec.upper()})", extendedDisplayTitle=f"{lang} ({codec.upper()})")
        seen.add(kind); rows.append(row)
    v, a = next(r for r in rows if r["streamType"] == 1), next(r for r in rows if r["streamType"] == 2)
    return v["width"], v["height"], v["codec"], a["codec"], a["channels"], rows

def meta(id, full=False):
    t, k = titles[id], key[id]
    stamp = NOW - 30 * DAY
    n = list(titles).index(id)
    out = {"ratingKey": str(k), "key": f"/library/metadata/{k}", "guid": f"plex://{t['type']}/d3m0{k:020d}", "type": t["type"],
           "title": t["title"], "summary": t.get("summary", ""), "year": t["year"], **({"originallyAvailableAt": t["date"]} if "date" in t else {}),
           "thumb": f"/library/metadata/{k}/thumb/{stamp}", "art": f"/library/metadata/{k}/art/{stamp}",
           "addedAt": NOW - (state["new"].index(id) + 1) * 80000 if id in state["new"] else NOW - (40 + n) * DAY, "updatedAt": stamp}
    if c := colours.get(id): out["UltraBlurColors"] = c
    tags = lambda xs: [{"tag": x} for x in xs]
    if t.get("studio"): out["studio"] = t["studio"]
    out["Genre"] = tags(t.get("genres", []))
    if t.get("director"): out["Director"] = [{"id": 9000 + n, "tag": t["director"]}]
    out["Role"] = [{"id": 9100 + n * 10 + i, "tag": a, "role": r} for i, (a, r) in enumerate(t.get("cast", []))]
    out["Collection"] = tags(c[1] for c in state["collections"] if id in c[2])
    section = "1" if t["type"] == "movie" else "2"
    out.update(librarySectionID=int(section), librarySectionTitle={"1": "Films", "2": "Shows"}[section], librarySectionKey=f"/library/sections/{section}")
    if t["type"] == "show":
        eps = episodes(id)
        out.update(key=f"/library/metadata/{k}/children", leafCount=len(eps), childCount=1,
                   viewedLeafCount=sum(e in state["watched"] for e in eps), duration=130000)
        return out
    if id in state["watched"]: out.update(viewCount=1, lastViewedAt=NOW - (3 + n) * DAY)
    if id in offsets: out.update(viewOffset=offsets[id] * 1000, lastViewedAt=NOW - 3600 * (1 + order.index(id) * 20))
    w, h, vc, ac, ch, rows = stream_rows(id, k)
    p = probe(id)
    duration = int(float(p["format"]["duration"]) * 1000) if p else t["duration"] * 1000
    size = film(id).stat().st_size if p else 90_000_000
    box = film(id).suffix[1:] if p else "mkv"
    out["duration"] = duration
    out["Media"] = [{"id": k, "duration": duration, "bitrate": int(size * 8 / duration), "width": w, "height": h, "aspectRatio": round(w / h, 2),
                     "audioChannels": ch, "audioCodec": ac, "videoCodec": vc, "videoResolution": "1080", "container": box, "videoFrameRate": "24p",
                     "Part": [{"id": k, "key": f"/library/parts/{k}/{stamp}/file.{box}", "duration": duration, "file": f"/films/{t['title']}.{box}",
                               "size": size, "container": box, **({"Stream": rows} if full else {})}]}]
    if t["type"] == "episode":
        s, sk = titles[t["show"]], key[t["show"]]
        out.update(index=t["index"], parentIndex=1, parentRatingKey=str(SEASON), grandparentRatingKey=str(sk), parentKey=f"/library/metadata/{SEASON}",
                   grandparentKey=f"/library/metadata/{sk}", parentTitle="Season 1", grandparentTitle=s["title"],
                   grandparentThumb=f"/library/metadata/{sk}/thumb/{stamp}", parentThumb=f"/library/metadata/{sk}/thumb/{stamp}",
                   grandparentArt=f"/library/metadata/{sk}/art/{stamp}", art=f"/library/metadata/{sk}/art/{stamp}")
    if full:
        marks = []
        if t.get("intro"): marks.append({"id": k * 10 + 5, "type": "intro", "startTimeOffset": t["intro"][0] * 1000, "endTimeOffset": t["intro"][1] * 1000})
        if t.get("credits"): marks.append({"id": k * 10 + 6, "type": "credits", "startTimeOffset": t["credits"] * 1000, "endTimeOffset": duration, "final": True})
        out["Marker"] = marks
    return out

@lru_cache(None)
def sound(k):
    f = songs[k][2]
    d = json.loads(subprocess.run(["ffprobe", "-v", "quiet", "-print_format", "json", "-show_streams", "-show_format", f], capture_output=True, text=True).stdout)
    a = next(x for x in d["streams"] if x["codec_type"] == "audio")
    tags = {k.lower(): v for k, v in {**d["format"].get("tags", {}), **a.get("tags", {})}.items()}
    codec = {"pcm_s24be": "aiff", "pcm_s16be": "aiff", "vorbis": "vorbis"}.get(a["codec_name"], a["codec_name"])
    depth = int(a.get("bits_per_raw_sample") or a.get("bits_per_sample") or 0) or None
    return {"duration": int(float(d["format"]["duration"]) * 1000), "bitrate": int(int(d["format"].get("bit_rate", 0)) / 1000), "codec": codec,
            "rate": int(a.get("sample_rate", 44100)), "depth": depth, "channels": int(a.get("channels", 2)), "title": tags.get("title"), "size": f.stat().st_size}

def plays(album, n):
    counts = mstate["plays"].get(album, [])
    return counts[n - 1] if n <= len(counts) else 0
def album_songs(id): return [k for k, (a, _, _) in songs.items() if a == id]
def artist_albums(id): return [b for b, a in albums.items() if a["artist"] == id]
def music_common(kind, k, title, thumb_key, art_of, added):
    stamp = NOW - 20 * DAY
    out = {"ratingKey": str(k), "key": f"/library/metadata/{k}" + ("/children" if kind != "track" else ""), "guid": f"plex://{kind}/d3m0{k:020d}", "type": kind,
           "title": title, "summary": "", "thumb": f"/library/metadata/{thumb_key}/thumb/{stamp}", "art": f"/library/metadata/{thumb_key}/art/{stamp}",
           "addedAt": added, "updatedAt": stamp, "librarySectionID": 3, "librarySectionTitle": "Music", "librarySectionKey": "/library/sections/3"}
    return out

def music_meta(k, full=False):
    kind, id = by_music[k]
    if kind == "artist":
        a = artists[id]; bs = artist_albums(id)
        out = music_common("artist", k, a["name"], k, a["artOf"], NOW - 70 * DAY)
        out.update(summary=a["summary"], childCount=len(bs), Genre=[{"tag": g} for g in a["genres"]], titleSort=a["name"].split()[-1] + ", " + a["name"].split()[0])
        if c := colours.get(id): out["UltraBlurColors"] = c
        n = sum(plays(b, i) for b in bs for i in range(1, 30))
        if n: out.update(viewCount=n, lastViewedAt=NOW - 3600 * (2 + min(mstate["recent"].index(b) for b in bs if b in mstate["recent"]) * 30))
        return out
    if kind == "album":
        b = albums[id]; ak = akey[b["artist"]]; ks = album_songs(id)
        out = music_common("album", k, b["title"], k, b["artOf"], NOW - (60 - list(albums).index(id) * 9) * DAY)
        out.update(parentRatingKey=str(ak), parentKey=f"/library/metadata/{ak}", parentTitle=artists[b["artist"]]["name"], parentThumb=f"/library/metadata/{ak}/thumb/1",
                   parentGuid=f"plex://artist/d3m0{ak:020d}", year=b["year"], originallyAvailableAt=f"{b['year']}-01-01", leafCount=len(ks), viewedLeafCount=sum(plays(id, songs[x][1]) > 0 for x in ks),
                   studio="Blender Foundation", Genre=[{"tag": g} for g in b["genres"]], Format=[{"tag": "Album"}], Subformat=[], loudnessAnalysisVersion="2")
        if c := colours.get(id): out["UltraBlurColors"] = c
        n = sum(plays(id, songs[x][1]) for x in ks)
        if n: out.update(viewCount=n, lastViewedAt=NOW - 3600 * (2 + mstate["recent"].index(id) * 30) if id in mstate["recent"] else NOW - 40 * DAY)
        return out
    id, n, f = songs[k]; b = albums[id]; bk = bkey[id]; ak = akey[b["artist"]]; snd = sound(k)
    names = dict(b.get("files", []) and [(i + 1, t) for i, (_, t) in enumerate(b["files"])])
    title = names.get(n) or snd["title"] or f.stem
    out = music_common("track", k, title, bk, b["artOf"], NOW - (60 - list(albums).index(id) * 9) * DAY)
    out.update(parentRatingKey=str(bk), grandparentRatingKey=str(ak), parentKey=f"/library/metadata/{bk}", grandparentKey=f"/library/metadata/{ak}",
               parentGuid=f"plex://album/d3m0{bk:020d}", grandparentGuid=f"plex://artist/d3m0{ak:020d}",
               parentTitle=b["title"], grandparentTitle=artists[b["artist"]]["name"], index=n, parentIndex=1, parentYear=b["year"], parentStudio="Blender Foundation",
               parentThumb=f"/library/metadata/{bk}/thumb/1", grandparentThumb=f"/library/metadata/{ak}/thumb/1", grandparentArt=f"/library/metadata/{ak}/art/1",
               duration=snd["duration"], musicAnalysisVersion="1", Genre=[{"tag": g} for g in b["genres"]])
    if v := plays(id, n): out.update(viewCount=v, lastViewedAt=NOW - 3600 * (2 + (mstate["recent"].index(id) if id in mstate["recent"] else 9) * 30) - n * 400)
    for i, r in mstate["rated"].get(id, []):
        if i == n: out["userRating"] = r
    ext = f.suffix[1:]
    stream = {"id": k * 10, "streamType": 2, "selected": True, "codec": snd["codec"], "index": 0, "channels": snd["channels"], "bitrate": snd["bitrate"],
              "samplingRate": snd["rate"], **({"bitDepth": snd["depth"]} if snd["depth"] else {}), "audioChannelLayout": "stereo",
              "displayTitle": f"{snd['codec'].upper()} (Stereo)", "extendedDisplayTitle": f"{snd['codec'].upper()} (Stereo)"}
    out["Media"] = [{"id": k, "duration": snd["duration"], "bitrate": snd["bitrate"], "audioChannels": snd["channels"], "audioCodec": snd["codec"], "container": ext,
                     "Part": [{"id": k, "key": f"/library/parts/{k}/{NOW - 20 * DAY}/file.{ext}", "duration": snd["duration"], "file": f"/music/{b['title']}/{f.name}",
                               "size": snd["size"], "container": ext, "Stream": [stream]}]}]
    return out

def playlist(n, full=False):
    title, items = mstate["playlists"][n]
    ks = [skey[(a, i)] for a, i in items if (a, i) in skey]
    return {"ratingKey": str(PLAYLIST + n), "key": f"/playlists/{PLAYLIST + n}/items", "guid": f"com.plexapp.agents.none://d3m0-p{n}", "type": "playlist",
            "title": title, "summary": "", "smart": False, "playlistType": "audio", "leafCount": len(ks), "duration": sum(sound(k)["duration"] for k in ks),
            "composite": f"/playlists/{PLAYLIST + n}/composite/{NOW}", "addedAt": NOW - (20 + n * 6) * DAY, "updatedAt": NOW - (2 + n) * DAY}

def playlist_items(n):
    _, items = mstate["playlists"][n]
    rows = []
    for i, (a, x) in enumerate(items):
        if (a, x) in skey: rows.append({**music_meta(skey[(a, x)]), "playlistItemID": 7000 + n * 100 + i})
    return rows

def episodes(show): return [i for i, t in titles.items() if t.get("show") == show]

def season():
    s = titles["caminandes"]; k = key["caminandes"]; eps = episodes("caminandes")
    return {"ratingKey": str(SEASON), "key": f"/library/metadata/{SEASON}/children", "guid": f"plex://season/d3m0{SEASON:020d}", "type": "season",
            "title": "Season 1", "index": 1, "parentIndex": 1, "parentRatingKey": str(k), "parentKey": f"/library/metadata/{k}", "parentTitle": s["title"],
            "thumb": f"/library/metadata/{k}/thumb/1", "art": f"/library/metadata/{k}/art/1", "leafCount": len(eps), "summary": s["summary"],
            "viewedLeafCount": sum(e in state["watched"] for e in eps), "addedAt": NOW - 60 * DAY, "updatedAt": NOW - 30 * DAY,
            "librarySectionID": 2, "librarySectionTitle": "Shows", "librarySectionKey": "/library/sections/2"}

def of(*types): return [i for i, t in titles.items() if t["type"] in types]
def hub(id, title, ids, kind="mixed"):
    return {"hubIdentifier": id, "key": f"/hubs/{id}", "title": title, "type": kind, "size": len(ids), "more": False, "promoted": True,
            "Metadata": [meta(i) for i in ids]}
def newest(*types): return sorted(of(*types), key=lambda i: -meta(i)["addedAt"])
def collection(n):
    s, title, ids = state["collections"][n]
    return {"ratingKey": str(300 + n), "key": f"/library/collections/{300 + n}/children", "guid": f"collection://d3m0-{n}", "type": "collection",
            "subtype": "movie", "title": title, "summary": "", "childCount": len(ids), "thumb": f"/library/metadata/{key[ids[0]]}/thumb/1",
            "art": f"/library/metadata/{key[ids[0]]}/art/1", "addedAt": NOW - 50 * DAY, "updatedAt": NOW - 30 * DAY,
            "librarySectionID": int(s), "librarySectionTitle": "Films"}

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): print("DEMO", self.command, urlsplit(self.path).path, flush=True) if "-v" in sys.argv else None
    def send(self, body, kind="application/json", status=200, extra=()):
        self.send_response(status); self.send_header("Content-Type", kind); self.send_header("Content-Length", str(len(body)))
        for k, v in extra: self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD": self.wfile.write(body)
    def box(self, rows=None, name="Metadata", **extra):
        c = {"size": len(rows or []), **extra}
        if rows is not None: c[name] = rows
        self.send(json.dumps({"MediaContainer": c}).encode())
    def page(self, rows):
        q = parse_qs(urlsplit(self.path).query)
        start = int(self.headers.get("X-Plex-Container-Start") or q.get("X-Plex-Container-Start", ["0"])[0])
        size = int(self.headers.get("X-Plex-Container-Size") or q.get("X-Plex-Container-Size", ["500"])[0])
        self.box(rows[start:start + size], totalSize=len(rows), offset=start)
    def file(self, path, kind):
        if not path.exists(): return self.send(b"", status=404)
        size, start, end, status = path.stat().st_size, 0, path.stat().st_size - 1, 200
        if m := re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", "")):
            start, end, status = int(m[1]), min(int(m[2] or size - 1), size - 1), 206
        if start >= size: return self.send(b"", status=416)
        self.send_response(status)
        for k, v in [("Content-Type", kind), ("Content-Length", str(end - start + 1)), ("Accept-Ranges", "bytes")]: self.send_header(k, v)
        if status == 206: self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if self.command == "HEAD": return
        with open(path, "rb") as f:
            f.seek(start); left = end - start + 1
            try:
                while left > 0 and (b := f.read(min(1 << 18, left))): self.wfile.write(b); left -= len(b)
            except (BrokenPipeError, ConnectionResetError): self.close_connection = True
    def picture(self, path):
        m = re.search(r"/library/metadata/(\d+)/(thumb|art)", unquote(path))
        if not m: return self.send(b"", status=404)
        k, what = int(m[1]), m[2]
        if k in by_music:
            kind, id = by_music[k]
            if kind == "track": id = songs[k][0]
            of_ = (artists.get(id) or albums.get(id))["artOf"]
            return self.file(media / "art" / (f"{of_}-art.jpg" if what == "art" else f"{id}-cover.jpg"), "image/jpeg")
        id = "caminandes" if k == SEASON else by_key.get(k)
        if not id: return self.send(b"", status=404)
        wide = titles[id]["type"] == "episode" or what == "art"
        if wide: id = titles[id].get("artOf", id)
        self.file(media / "art" / f"{id}-{'art' if wide else 'poster'}.jpg", "image/jpeg")
    def write_dropped(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n: self.rfile.read(n)
        self.box()
    do_PUT = do_POST = do_DELETE = write_dropped
    def do_HEAD(self): self.do_GET()
    def do_GET(self):
        u = urlsplit(self.path); p, q = u.path, parse_qs(u.query)
        if p == "/identity": return self.box(machineIdentifier=MACHINE, version="1.43.5", claimed=True)
        if p in ("/:/timeline", "/:/scrobble", "/:/unscrobble", "/:/progress"): return self.box()
        if p == "/library/sections/watchlist/all": return self.page([meta(i) for i in state["watchlist"]])
        if p == "/library/sections":
            return self.box([{"key": k, "type": ty, "title": ti, "agent": f"tv.plex.agents.{ty}", "scanner": "Plex", "language": "en-US",
                              "uuid": f"d3m0-{k}", "updatedAt": NOW, "createdAt": NOW - 90 * DAY, "scannedAt": NOW, "content": True, "directory": True, "hidden": 0}
                             for k, ty, ti in [("1", "movie", "Films"), ("2", "show", "Shows"), ("3", "artist", "Music")]], "Directory", title1="Plex Library")
        if p == "/library/sections/3/all":
            ty = q.get("type", ["8"])[0]
            rows = [music_meta(k) for k, (kind, _) in by_music.items() if kind == {"8": "artist", "9": "album", "10": "track"}.get(ty)]
            since = int(next((v[0] for k, v in q.items() if k.startswith("updatedAt")), "0") or 0)
            return self.page([r for r in rows if r["updatedAt"] > since])
        if m := re.fullmatch(r"/library/sections/(\d+)/all", p):
            kind = {"1": "movie", "2": "show", "3": "season", "4": "episode"}.get(q.get("type", [""])[0], "movie" if m[1] == "1" else "show")
            rows = [season()] if kind == "season" else [meta(i) for i in of(kind)]
            if (kind == "movie") != (m[1] == "1"): rows = []
            since = int(next((v[0] for k, v in q.items() if k.startswith("updatedAt")), "0") or 0)
            return self.page([r for r in rows if r["updatedAt"] > since])
        if m := re.fullmatch(r"/library/sections/(\d+)/collections", p):
            return self.page([collection(n) for n, c in enumerate(state["collections"]) if c[0] == m[1]])
        if m := re.fullmatch(r"/library/collections/(\d+)/children", p): return self.page([meta(i) for i in state["collections"][int(m[1]) - 300][2]])
        if m := re.fullmatch(r"/library/metadata/([\d,]+)", p):
            ks = [int(x) for x in m[1].split(",")]
            if any(k in by_music or k >= PLAYLIST for k in ks):
                return self.box([music_meta(k, full=True) if k in by_music else playlist(k - PLAYLIST) for k in ks
                                 if k in by_music or 0 <= k - PLAYLIST < len(mstate["playlists"])])
            return self.box([season() if k == SEASON else collection(k - 300) if 300 <= k < 400 else meta(by_key[k], full=True) for k in ks if k in by_key or k == SEASON or 300 <= k < 300 + len(state["collections"])])
        if m := re.fullmatch(r"/library/metadata/(\d+)/(children|allLeaves)", p):
            k = int(m[1])
            if k in by_music:
                kind, id = by_music[k]
                if kind == "artist" and m[2] == "children": return self.page([music_meta(bkey[b]) for b in artist_albums(id)])
                if kind == "artist": return self.page([music_meta(x) for b in artist_albums(id) for x in album_songs(b)])
                return self.page([music_meta(x, full=True) for x in album_songs(id)])
            if m[2] == "children" and by_key.get(k) == "caminandes": return self.page([season()])
            return self.page([meta(i) for i in episodes("caminandes")])
        if m := re.fullmatch(r"/library/metadata/(\d+)/related", p):
            id = by_key.get(int(m[1])); mates = [c for c in state["collections"] if id in c[2]]
            like = [i for i in of("movie") if i != id and set(titles[i]["genres"]) & set(titles.get(id, {}).get("genres", []))][:10]
            return self.box([hub(f"related.{n}", c[1], [i for i in c[2] if i != id], "movie") for n, c in enumerate(mates)] + [hub("similar", "More Like This", like, "movie")], "Hub")
        if p == "/hubs/continueWatching/items": return self.page([meta(i) for i in order])
        if p == "/hubs": return self.box([hub("home.continue", "Continue Watching", order), hub("home.movies.recent", "Recently Added Films", newest("movie"), "movie"),
                                          hub("home.television.recent", "Recently Added Shows", of("show"), "show")], "Hub")
        if p == "/hubs/sections/3":
            recent = [bkey[b] for b in mstate["recent"]]
            new = sorted(bkey.values(), key=lambda k: -music_meta(k)["addedAt"])
            def mhub(id, title, ks, kind): return {"hubIdentifier": id, "key": f"/hubs/{id}", "title": title, "type": kind, "size": len(ks), "more": False,
                                                   "promoted": True, "Metadata": [music_meta(k) for k in ks]}
            return self.box([mhub("music.recent.played", "Recently Played", recent, "album"), mhub("music.recent.added", "Recently Added", new, "album"),
                             mhub("music.artists", "Artists", list(akey.values()), "artist")], "Hub")
        if p.startswith("/hubs/sections/"):
            ids = newest("movie") if p.endswith("/1") else of("show")
            return self.box([hub(f"recent.{p[-1]}", "Recently Added", ids)], "Hub")
        if p == "/hubs/search":
            s = q.get("query", [""])[0].lower()
            def found(kind): return [music_meta(k) for k, (kd, _) in by_music.items() if kd == kind and s in music_meta(k)["title"].lower()]
            return self.box([{"hubIdentifier": kd, "type": kd, "title": t, "size": len(r), "Metadata": r} for kd, t, r in
                             [("artist", "Artists", found("artist")), ("album", "Albums", found("album")), ("track", "Songs", found("track"))] if r] +
                            [hub("movie", "Films", [i for i in of("movie") if s in titles[i]["title"].lower()], "movie"),
                             hub("show", "Shows", [i for i in of("show") if s in titles[i]["title"].lower()], "show")], "Hub")
        if p == "/photo/:/transcode": return self.picture(q.get("url", [""])[0])
        if re.fullmatch(r"/library/metadata/\d+/(thumb|art)(/\d+)?", p): return self.picture(p)
        if (m := re.fullmatch(r"/library/parts/(\d+)/\d+/file\.(\w+)", p)) and int(m[1]) in songs:
            return self.file(songs[int(m[1])][2], MIME.get(m[2], "application/octet-stream"))
        if m := re.fullmatch(r"/library/parts/(\d+)/\d+/file\.\w+", p):
            f = film(by_key.get(int(m[1]), "-"))
            return self.file(f, "video/x-matroska") if f else self.send(b"", status=404)
        if p == "/playlists":
            return self.page([playlist(n) for n in range(len(mstate["playlists"]))] if q.get("playlistType", ["audio"])[0] == "audio" else [])
        if m := re.fullmatch(r"/playlists/(\d+)", p): return self.box([playlist(int(m[1]) - PLAYLIST)])
        if m := re.fullmatch(r"/playlists/(\d+)/items", p): return self.page(playlist_items(int(m[1]) - PLAYLIST))
        if m := re.fullmatch(r"/playlists/(\d+)/composite/\d+", p):
            first = mstate["playlists"][int(m[1]) - PLAYLIST][1][0][0]
            return self.file(media / "art" / f"{first}-cover.jpg", "image/jpeg")
        self.send(b'{"MediaContainer":{"size":0}}', status=200 if p.startswith("/hubs") or p.endswith(("/posters", "/arts")) else 404)

if __name__ == "__main__":
    port = next((int(a) for a in sys.argv[1:] if a.isdigit()), 32499)
    print(f"Demo server on http://127.0.0.1:{port}", flush=True)
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
