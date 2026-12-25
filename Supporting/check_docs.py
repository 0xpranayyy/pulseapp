#!/usr/bin/env python3
"""Every link and picture in the guides leads somewhere, and the gallery is complete.

  python3 Supporting/check_docs.py
"""
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parent.parent
LINKS = re.compile(r'\]\(([^)\s]+)\)|(?:src|srcset|href)="([^"]+)"')


def slug(heading):
    """The anchor GitHub gives a heading."""
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading).strip().lower()
    return re.sub(r"[^\w\- ]", "", text).replace(" ", "-")


def prose(path):
    return re.sub(r"```.*?```", "", path.read_text(), flags=re.S)


tracked = subprocess.run(["git", "ls-files", "-co", "--exclude-standard", "*.md"], cwd=ROOT, capture_output=True, text=True).stdout.split("\n")
pages = [ROOT / name for name in tracked if name and (ROOT / name).exists() and not name.startswith("website/src")]
problems, count = [], 0
for page in pages:
    for match in LINKS.finditer(prose(page)):
        link = match[1] or match[2]
        if re.match(r"[a-z]+:", link):
            continue
        count += 1
        name, _, anchor = unquote(link).partition("#")
        target = (page.parent / name).resolve() if name else page
        if not target.exists():
            problems.append(f"{page.relative_to(ROOT)}: {link} doesn't exist")
        elif anchor and target.suffix == ".md" and anchor not in {slug(h) for h in re.findall(r"^#+ (.+)$", prose(target), flags=re.M)}:
            problems.append(f"{page.relative_to(ROOT)}: {link} has no such heading")

print("\n".join(problems) or f"{count} links in {len(pages)} pages, all good")
gallery = subprocess.run([sys.executable, str(ROOT / "Supporting/screenshots/gallery.py"), "--check"])
sys.exit(1 if problems or gallery.returncode else 0)
