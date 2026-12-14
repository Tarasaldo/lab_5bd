"""Рендерить текстовий вивід psql з docs/output/*.txt у PNG «терміналу» для звіту."""
import glob, os, re
from pygments import highlight
from pygments.lexers import TextLexer
from pygments.formatters import ImageFormatter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP = re.compile(r"^(Pager usage is off\.|Output format|Timing is (on|off)\.|SET$|Default footer)")
for path in sorted(glob.glob(os.path.join(ROOT, "docs", "output", "*.txt"))):
    lines = [l.rstrip() for l in open(path, encoding="utf-8-sig").read().splitlines()]
    lines = [l[:170] for l in lines if not SKIP.match(l)]
    text = "\n".join(lines).strip("\n") + "\n"
    fmt = ImageFormatter(style="github-dark", font_name="Consolas", font_size=15,
                         line_numbers=False, line_pad=3, image_pad=12)
    out = os.path.join(ROOT, "docs", "screenshots", os.path.basename(path)[:-4] + ".png")
    open(out, "wb").write(highlight(text, TextLexer(), fmt))
    print(os.path.basename(out), len(lines))
