"""Generate locales/<code>.json from build/strings.json (extracted by Cmdchest.ps1 -DumpStrings)."""
import json, re, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGS = [
    ("es", "es"), ("fr", "fr"), ("de", "de"), ("zh", "zh-CN"), ("hi", "hi"),
    ("pt", "pt"), ("ru", "ru"), ("ja", "ja"), ("id", "id"), ("tr", "tr"),
]
PROTECT = ["Cmdchest"]
TOKENS = {"{0}": "\ue000", "{1}": "\ue001", "{2}": "\ue002"}


def protect(s):
    for i, w in enumerate(PROTECT):
        s = s.replace(w, chr(0xE100 + i))
    for k, v in TOKENS.items():
        s = s.replace(k, v)
    return s.replace("\n", " ")


def restore(s):
    for i, w in enumerate(PROTECT):
        s = s.replace(chr(0xE100 + i), w)
    for k, v in TOKENS.items():
        s = s.replace(v, k)
    return s


def gtx(text, tl, tries=3):
    url = ("https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl="
           + tl + "&dt=t&q=" + urllib.parse.quote(text))
    for n in range(tries):
        try:
            with urllib.request.urlopen(url, timeout=30) as r:
                data = json.loads(r.read().decode("utf-8"))
            return "".join(seg[0] for seg in data[0] if seg[0])
        except Exception:
            time.sleep(1.5 * (n + 1))
    return None


def translate_block(lines, tl):
    """Translate a list of single-line strings, preserving count; returns list or None."""
    joined = "\n".join(lines)
    out = gtx(joined, tl)
    if out is None:
        return None
    parts = out.split("\n")
    if len(parts) == len(lines):
        return parts
    # fall back to one request per line
    res = []
    for l in lines:
        t = gtx(l, tl)
        if t is None:
            return None
        res.append(t.replace("\n", " "))
    return res


def translate_all(texts, tl, size=45):
    out = [None] * len(texts)
    with ThreadPoolExecutor(max_workers=4) as ex:
        futs = []
        for i in range(0, len(texts), size):
            chunk = texts[i:i + size]
            futs.append((i, ex.submit(translate_block, [protect(x) for x in chunk], tl)))
        for i, f in futs:
            r = f.result()
            if r is None:
                raise RuntimeError(f"translation failed for {tl} at {i}")
            for j, v in enumerate(r):
                out[i + j] = restore(v.strip())
    return out


def main():
    data = json.loads((ROOT / "build" / "strings.json").read_text(encoding="utf-8-sig"))
    ui, cats, items = data["ui"], data["cats"], data["items"]
    todo_codes = sys.argv[1:] or [c for c, _ in LANGS]
    for code, tl in LANGS:
        if code not in todo_codes:
            continue
        dest = ROOT / "locales" / f"{code}.json"
        # collect strings in a stable order; skip already translated (resume support)
        keys, texts = [], []

        def add(tag, s):
            if s and s.strip():
                keys.append(tag)
                texts.append(s)

        for k, v in ui.items():
            add(("ui", k), v)
        for k, v in cats.items():
            add(("cat", k, "t"), v["t"])
            add(("cat", k, "d"), v["d"])
        for name, arr in items.items():
            for idx, s in enumerate(arr):
                if idx == 0 or idx == 1 or s:
                    add(("item", name, idx), s)
        cache = {"ui": {}, "cats": {}, "items": {}}
        done = set()
        if dest.exists():
            try:
                old = json.loads(dest.read_text(encoding="utf-8"))
                cache = {"ui": old.get("ui", {}), "cats": old.get("cats", {}), "items": old.get("items", {})}
                done = set(old.get("_done", []))
            except Exception:
                pass
        pend_idx = [i for i, k in enumerate(keys) if json.dumps(k) not in done]
        print(f"[{code}] {len(pend_idx)}/{len(keys)} strings to translate", flush=True)
        if pend_idx:
            res = translate_all([texts[i] for i in pend_idx], tl)
            for i, v in zip(pend_idx, res):
                tag = keys[i]
                if tag[0] == "ui":
                    cache["ui"][tag[1]] = v
                elif tag[0] == "cat":
                    cache["cats"].setdefault(tag[1], {})[tag[2]] = v
                else:
                    it = cache["items"].setdefault(tag[1], [None, None, None])
                    while len(it) <= tag[2]:
                        it.append(None)
                    it[tag[2]] = v
                done.add(json.dumps(tag))
        # assemble final pack
        pack = {"code": code, "name": None, "ui": {}, "cats": {}, "items": {}}
        names = {"es": "Español", "fr": "Français", "de": "Deutsch", "zh": "简体中文", "hi": "हिन्दी",
                 "pt": "Português", "ru": "Русский", "ja": "日本語", "id": "Bahasa Indonesia", "tr": "Türkçe"}
        pack["name"] = names[code]
        pack["ui"] = {k: cache["ui"].get(k, ui[k]) for k in ui}
        pack["cats"] = {k: {"t": cache["cats"].get(k, {}).get("t", v["t"]),
                            "d": cache["cats"].get(k, {}).get("d", v["d"])} for k, v in cats.items()}
        for name, arr in items.items():
            tr = cache["items"].get(name, [])
            out = []
            for idx, s in enumerate(arr):
                v = tr[idx] if idx < len(tr) and tr[idx] else None
                out.append(v if v else s)
            pack["items"][name] = out
        dest.write_text(json.dumps(pack, ensure_ascii=False, indent=1), encoding="utf-8")
        print(f"[{code}] wrote {dest.name}: {len(pack['items'])} items, {len(pack['ui'])} ui", flush=True)


if __name__ == "__main__":
    main()
