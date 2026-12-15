"""Build the Arabic README with real RTL rendering on GitHub.

- Wraps the prose in <div dir="rtl"> so headings, lists and tables flow right-to-left.
- Wraps every Latin/number run in Unicode bidi isolates (LRI ... PDI) so mixed English
  words such as Windows, Cmdchest, DISM or 297 keep their left-to-right order and do
  not push the punctuation around them.
Input:  build/README.ar.src.md   Output: README.ar.md
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LRI, PDI = "\u2066", "\u2069"
LATIN_RUN = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9._+#\-/]*[A-Za-z0-9])?")
PH0 = 0xE300  # private-use placeholders for protected spans


def isolate_latin(text):
    out, i = [], 0
    while i < len(text):
        m = LATIN_RUN.match(text, i)
        if m:
            out.append(LRI + m.group(0) + PDI)
            i = m.end()
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def process_line(line, in_fence):
    st = line.strip()
    if st.startswith("```"):
        return line, not in_fence
    if in_fence or not st:
        return line, in_fence
    if st.startswith("<"):
        return line, in_fence
    if st.startswith("|"):
        cells = [c.strip() for c in st.strip("|").split("|")]
        if cells and all(c and set(c) <= set("-: ") for c in cells):
            return line, in_fence
        return "| " + " | ".join(isolate_latin(c) for c in cells) + " |", in_fence
    # isolate Latin words inside markdown link labels
    line = re.sub(r"\[([^\]]+)\]\(([^)]+)\)",
                  lambda m: "[" + isolate_latin(m.group(1)) + "](" + m.group(2) + ")", line)
    # protect links, inline code and URLs from the Latin isolator
    saved = []
    def save(m):
        saved.append(m.group(0))
        return chr(PH0 + len(saved) - 1)
    line = re.sub(r"\[[^\]]+\]\([^)]+\)|`[^`]+`|https?://\S+", save, line)
    m = re.match(r"^(\s*(?:#+\s+|[-*]\s+|\d+\.\s+)?)(.*)$", line)
    prefix, body = m.group(1), m.group(2)
    body = isolate_latin(body)
    for idx, chunk in enumerate(saved):
        body = body.replace(chr(PH0 + idx), chunk)
    return prefix + body, in_fence


def main():
    src = (ROOT / "build" / "README.ar.src.md").read_text(encoding="utf-8")
    lines = src.split("\n")
    out, in_fence = [], False
    for ln in lines:
        new, in_fence = process_line(ln, in_fence)
        out.append(new)
    text = "\n".join(out)
    marker = "\n---\n"
    idx = text.index(marker)
    head, body = text[:idx], text[idx:]
    result = head.rstrip() + "\n\n<div dir=\"rtl\">\n" + body.rstrip() + "\n\n</div>\n"
    (ROOT / "README.ar.md").write_text(result, encoding="utf-8")
    print("wrote README.ar.md", len(result), "chars")


if __name__ == "__main__":
    main()
