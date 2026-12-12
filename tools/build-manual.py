#!/usr/bin/env python3
"""Builds the technician manual of DentalOS Server Setup as printable HTML and PDF.

    python tools/build-manual.py <output folder> [--chrome <path to chrome/edge>]

Sources: docs/manuel/*.md (Markdown). HTML: one self-contained file per document (A4 print stylesheet, no external
resource). PDF: printed by a headless Chromium browser (Chrome or Edge) when one is found; otherwise HTML only.
Requires the « markdown » Python package (pip install --user markdown).
"""
import html, os, re, shutil, subprocess, sys
import markdown

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "docs", "manuel")
ORDER = ["manuel-technicien", "guide-rapide", "fiche-confiance", "checklists", "fiche-intervention"]
VERSION = open(os.path.join(ROOT, "VERSION"), encoding="utf-8").read().strip()

CSS = """
@page { size: A4; margin: 16mm 14mm 18mm 14mm; @bottom-center { content: counter(page); } }
* { box-sizing: border-box; }
body { font: 10.5pt/1.45 "Segoe UI", system-ui, -apple-system, Roboto, sans-serif; color: #1b1f24; background: #fff; margin: 0; }
main { max-width: 190mm; margin: 0 auto; padding: 6mm 0; }
header.doc { border-bottom: 2px solid #1b1f24; margin-bottom: 6mm; padding-bottom: 2mm; display: flex; justify-content: space-between; font-size: 9pt; color: #59636e; }
h1 { font-size: 18pt; margin: 0 0 4mm; } h2 { font-size: 13.5pt; margin: 7mm 0 2mm; border-bottom: 1px solid #d8dee4; padding-bottom: 1mm; page-break-after: avoid; }
h3 { font-size: 11.5pt; margin: 5mm 0 1.5mm; page-break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 2mm 0 3mm; page-break-inside: auto; font-size: 9.5pt; }
tr { page-break-inside: avoid; } th, td { border: 1px solid #c8ced5; padding: 1.2mm 1.8mm; text-align: left; vertical-align: top; } th { background: #f2f4f6; }
code { font: 9pt Consolas, "Cascadia Mono", ui-monospace, monospace; background: #f2f4f6; padding: 0 1mm; border-radius: 1mm; }
pre { background: #f6f8fa; border: 1px solid #d8dee4; border-radius: 1.5mm; padding: 2mm 3mm; white-space: pre-wrap; word-break: break-all; page-break-inside: avoid; }
pre code { background: none; padding: 0; }
blockquote { margin: 2mm 0; padding: 1.5mm 3mm; border-left: 3px solid #9a6700; background: #fff8e5; }
hr { border: 0; border-top: 1px solid #d8dee4; margin: 5mm 0; }
li { margin: 0.6mm 0; }
footer.doc { margin-top: 8mm; font-size: 8.5pt; color: #59636e; border-top: 1px solid #d8dee4; padding-top: 2mm; }
@media screen { body { background: #eef1f4; } main { background: #fff; padding: 12mm 14mm; margin: 8mm auto; box-shadow: 0 1px 4px rgba(0,0,0,.15); } }
"""

def render(name):
    text = open(os.path.join(SRC, name + ".md"), encoding="utf-8").read()
    text = re.sub(r"^- \[ \] ", "- ☐ ", text, flags=re.M)          # printable check boxes
    body = markdown.markdown(text, extensions=["tables", "fenced_code", "sane_lists"])
    title = re.search(r"^# (.+)$", text, re.M).group(1)
    return f"""<!doctype html><html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>{html.escape(title)}</title>
<style>{CSS}</style></head><body><main>
<header class="doc"><span>DentalOS Server Setup — {html.escape(VERSION)}</span><span>Document technicien</span></header>
{body}
<footer class="doc">DentalOS Server Setup {html.escape(VERSION)} · Apache 2.0 · « DentalOS Local » et « DentalOS » sont des
marques de leur titulaire · Ce document ne contient aucun secret.</footer>
</main></body></html>"""

def find_browser(explicit):
    for c in [explicit,
              r"C:\Program Files\Google\Chrome\Application\chrome.exe",
              r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
              shutil.which("google-chrome"), shutil.which("chromium"), shutil.which("chromium-browser")]:
        if c and os.path.isfile(c):
            return c
    return None

def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    out = os.path.abspath(args[0]); os.makedirs(out, exist_ok=True)
    browser = find_browser(args[args.index("--chrome") + 1] if "--chrome" in args else None)
    for name in ORDER:
        page = os.path.join(out, name + ".html")
        open(page, "w", encoding="utf-8").write(render(name))
        print("HTML", page)
        if browser:
            pdf = os.path.join(out, name + ".pdf")
            url = "file:///" + page.replace("\\", "/")
            subprocess.run([browser, "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                            f"--print-to-pdf={pdf}", url], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
            print("PDF ", pdf, os.path.getsize(pdf), "octets")
    if not browser:
        print("aucun navigateur Chromium trouvé : PDF non produits (imprimer les HTML en PDF depuis un navigateur)")

if __name__ == "__main__":
    main()
