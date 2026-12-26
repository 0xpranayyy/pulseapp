#!/usr/bin/env python3
"""Static checks for the app targets, which have no compiler here.

`PulseCore` is compiled and tested on every change, but `Pulse`,
`PulseWidgets` and `PulseWatch` need the iOS SDK and so are only ever parsed.
These checks cover the mistakes that parsing cannot catch and that the recent
rounds of bulk editing actually produced:

  1. a property referenced inside a type that never declares it
     (the nine "cannot find 'theme' in scope" errors in ActivityView)
  2. a stored property whose default references another instance member
     (PriceChart's `var tint: Color = theme.onField`)
  3. a member read off one of our namespaces that does not exist
     (fallout from renaming the palette)
  4. a file using PulseCore types without importing PulseCore
     (States.swift, after Palette moved)

It is deliberately conservative: it reports only what it can establish from
the text, and prints its false-positive reasoning rather than hiding it.

Usage:  python3 Supporting/check_sources.py
Exits non-zero if anything is found.
"""
import re
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_DIRS = ["Pulse", "PulseWidgets", "PulseWatch"]
CORE_DIR = "PulseCore/Sources"

app_files = [f for d in APP_DIRS for f in (ROOT / d).rglob("*.swift")]
core_files = list((ROOT / CORE_DIR).rglob("*.swift"))
text = {f: f.read_text() for f in app_files + core_files}


def strip_comments(src: str) -> str:
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
    return re.sub(r'//.*', '', src)


def top_level_types(src: str):
    """Yields (name, body) for each type declared at column zero."""
    lines = src.splitlines()
    decls = [
        (i, m.group(1))
        for i, line in enumerate(lines)
        if (m := re.match(r'^(?:public |internal )?(?:final )?'
                          r'(?:struct|class|enum|actor) (\w+)', line))
    ]
    for n, (start, name) in enumerate(decls):
        end = decls[n + 1][0] if n + 1 < len(decls) else len(lines)
        yield name, "\n".join(lines[start:end])


def check_undeclared_properties():
    """(1) `foo.` used inside a type that never declares `foo`."""
    watched = ["theme", "environment", "dismiss", "model", "session",
               "settings", "store", "liveActivity", "selection"]
    out = []
    for f in app_files:
        for name, body in top_level_types(text[f]):
            code = strip_comments(body)
            for w in watched:
                if not re.search(r'(?<![\w.])' + w + r'\.', code):
                    continue
                # A property-wrapper declaration carries no type annotation
                # (`@Environment(...) private var environment`), so the name
                # may be followed by a newline rather than `:` or `=`.
                declared = re.search(
                    r'(?:var|let)\s+' + w + r'\s*(?:[:={]|$)|'  # property
                    r'\b' + w + r'\s*:\s*\w|'                  # parameter
                    r'let\s*\(\s*' + w + r'\b',                # tuple binding
                    code, re.M)
                if not declared:
                    out.append(f"{f.name}:{name} uses `{w}.` but never declares it")
    return out


def check_property_defaults():
    """(2) a stored property default that reads another instance member."""
    members = ["theme", "model", "points", "event", "market", "order",
               "item", "request", "page", "book"]
    out = []
    for f in app_files:
        for n, line in enumerate(text[f].splitlines(), 1):
            m = re.match(r'\s+(?:var|let)\s+\w+\s*:\s*[\w.\[\]<>?]+\s*=\s*(.+)$', line)
            if not m:
                continue
            for member in members:
                if re.search(r'(?<![\w.])' + member + r'\.', m.group(1)):
                    out.append(f"{f.name}:{n} default value reads `{member}.` — "
                               f"instance members are unavailable in property initializers")
    return out


def namespace_members(name: str, files) -> set:
    found = set()
    for f in files:
        src = text[f]
        m = re.search(r'(?:public )?enum ' + name + r'\b[^{]*\{', src)
        if not m:
            continue
        depth, i = 1, m.end()
        while i < len(src) and depth:
            depth += (src[i] == '{') - (src[i] == '}')
            i += 1
        body = src[m.end():i]
        for pattern in (r'(?:static )?(?:let|var|func)\s+(\w+)',
                        r'(?:enum|struct|class)\s+(\w+)',
                        r'case\s+(\w+)'):
            found |= set(re.findall(pattern, body))
    return found


def check_namespace_members():
    """(3) `Palette.foo` where `foo` is not declared on Palette."""
    namespaces = {
        "Palette": core_files, "Brand": core_files, "Format": core_files, "ActivityFormat": core_files,
        "Typography": app_files, "Layout": app_files, "Motion": app_files,
        "BrandFont": app_files,
    }
    out = []
    for ns, where in namespaces.items():
        declared = namespace_members(ns, where)
        if not declared:
            out.append(f"could not index namespace {ns} — check the pattern")
            continue
        for f in app_files + core_files:
            code = strip_comments(text[f])
            for m in re.finditer(r'(?<![\w.])' + ns + r'\.(\w+)', code):
                if m.group(1) not in declared:
                    line = code[:m.start()].count("\n") + 1
                    out.append(f"{f.name}:{line} {ns}.{m.group(1)} is not declared")
    return out


def check_imports():
    """(4) a file using PulseCore types without importing the module."""
    needle = re.compile(
        r'\bPalette\.|\bFormat\.|\bActivityFormat\.|\bQuoteEngine\.|'
        r'\bOrderValidator\.|\bTradingService\b|\bMarketActivityAttributes\b|'
        r': *(?:Market|Event|OrderBook|Position|ActivityItem|OpenOrder|MarketTrade|Holder)\b')
    out = []
    for f in app_files:
        if needle.search(strip_comments(text[f])) and \
                not re.search(r'^import PulseCore', text[f], re.M):
            out.append(f"{f.name} uses PulseCore types without `import PulseCore`")
    return out


def internal_core_members():
    """Members PulseCore declares without `public`, keyed by how the app
    would spell a use of them: `Type(label:` for initialisers and
    `Type.member` for statics."""
    spellings = {}
    for f in core_files:
        lines = strip_comments(text[f]).splitlines()
        owner, depth, owner_depth = None, 0, None
        for line in lines:
            stripped = line.strip()
            m = re.match(r'(?:public\s+)?(?:final\s+)?(?:extension|enum|struct|class|actor)\s+(\w+)', stripped)
            if m and owner is None:
                owner, owner_depth = m.group(1), depth
            if owner and depth == owner_depth + 1 and not re.match(r'(public|private|fileprivate|open)\b', stripped):
                init = re.match(r'(?:convenience\s+)?init\((\w+)\s*:', stripped)
                if init and init.group(1) != "from":
                    spellings[f"{owner}({init.group(1)}:"] = f.name
                static = re.match(r'static\s+(?:func|let|var)\s+(\w+)', stripped)
                if static:
                    spellings[f"{owner}.{static.group(1)}"] = f.name
            depth += line.count("{") - line.count("}")
            if owner and depth <= owner_depth:
                owner, owner_depth = None, None
    return spellings


def check_core_visibility():
    """(5) the app using a PulseCore member that is not `public`.

    The app targets are only ever parsed here, and parsing cannot see access
    control, so this has reached Xcode twice: `PreparedOrder`'s memberwise
    init, then `Color(hex:)`. Each time the fix was one keyword.
    """
    spellings = internal_core_members()
    out = []
    for f in app_files:
        code = strip_comments(text[f])
        for spelling, origin in spellings.items():
            pattern = r'(?<![\w.])' + re.escape(spelling) + (r'\b' if spelling[-1].isalnum() else '')
            for m in re.finditer(pattern, code):
                line = code[:m.start()].count("\n") + 1
                out.append(f"{f.name}:{line} {spelling.rstrip(':(')} is internal in {origin}")
    return out


def check_fonts():
    """(6) fonts the app names but does not ship.

    A missing or misnamed font is not an error on iOS: `Font.custom` quietly
    falls back to San Francisco and the app looks almost right. So every
    `UIAppFonts` entry must exist under Pulse/Resources/Fonts, and every
    `BrandFont` name must match a bundled file (the build script names each
    file after its PostScript name and prints both to prove it).
    """
    fonts_dir = ROOT / "Pulse/Resources/Fonts"
    bundled = {f.stem for f in fonts_dir.glob("*.[ot]tf")}
    out = []
    plist = (ROOT / "Supporting/Info.plist").read_text()
    block = re.search(r'<key>UIAppFonts</key>\s*<array>(.*?)</array>', plist, re.S)
    listed = re.findall(r'<string>([^<]+)</string>', block.group(1)) if block else []
    for name in listed:
        if not (fonts_dir / name).exists():
            out.append(f"Info.plist UIAppFonts lists {name}, which is not in Pulse/Resources/Fonts")
    typography = text[ROOT / "Pulse/DesignSystem/Typography.swift"]
    for name in re.findall(r'case \w+ = "([\w-]+)"', typography):
        if name not in bundled:
            out.append(f"Typography.swift names font {name}, which is not bundled")
        elif f"{name}.ttf" not in listed and f"{name}.otf" not in listed:
            out.append(f"{name} is bundled but missing from UIAppFonts, so it never registers")
    return out


def check_self_reference():
    """(7) `let rotated = rotated(...)`.

    Naming a local after the function that produces it makes the call refer
    to the half-declared local — "variable used within its own initial
    value". Valid syntax, so parsing passes it; Pip.swift shipped one.
    """
    out = []
    for f in app_files:
        code = strip_comments(text[f])
        for m in re.finditer(r'\b(?:let|var)\s+(\w+)\s*=\s*(?:try\s+|await\s+)*\1\(', code):
            line = code[:m.start()].count("\n") + 1
            out.append(f"{f.name}:{line} `{m.group(1)}` is initialised by calling `{m.group(1)}(...)`")
    return out


# Public names that a third-party SDK also declares. In a file importing both
# PulseCore and that SDK, an unqualified use is "ambiguous for type lookup" —
# an Xcode-only error the Linux parse cannot see.
AMBIGUOUS_NAMES = {
    # WalletConnectSigner (re-exported by ReownAppKit) declares its own
    # `public protocol EthereumSigner`.
    "ReownAppKit": ["EthereumSigner"],
}


def check_ambiguous_names():
    """(8) PulseCore names that clash with an imported SDK's, used unqualified."""
    out = []
    for f in app_files:
        code = strip_comments(text[f])
        for module, names in AMBIGUOUS_NAMES.items():
            if not re.search(rf"^\s*(@\w+\s+)*import\s+{module}\b", code, re.M):
                continue
            for name in names:
                for m in re.finditer(rf"(?<![\w.]){name}\b", code):
                    line = code[:m.start()].count("\n") + 1
                    out.append(f"{f.name}:{line} `{name}` is declared by both PulseCore and "
                               f"{module}; write `PulseCore.{name}`")
    return out


SECRET_NAMES = re.compile(
    r"\b(privateKey\w*|\w*PrivateKey\w*|keyHex|\w*Secret\b|secret|passphrase|mnemonic|seedPhrase|recoveryPhrase)\b"
)
LOG_CALL = re.compile(r"\b(print|debugPrint|NSLog|dump)\s*\(|\blog\.(error|info|debug|notice|warning|fault|trace)\s*\(")


def check_secret_logging():
    """(9) key material interpolated into a log or print call.

    A log line is the easiest way for a key to leave the device by accident:
    sysdiagnose bundles and crash reports carry them. Flags any print/log
    call whose own line mentions a secret-looking identifier.
    """
    out = []
    for f in app_files + core_files:
        code = strip_comments(text[f])
        for lineno, line in enumerate(code.splitlines(), 1):
            if LOG_CALL.search(line) and SECRET_NAMES.search(line):
                out.append(f"{f.name}:{lineno} a log/print call mentions "
                           f"`{SECRET_NAMES.search(line).group(1)}`")
    return out


def check_privacy_declarations():
    """(10) Face ID used without its Info.plist string, or no privacy manifest.

    iOS terminates an app that touches Face ID without
    NSFaceIDUsageDescription, and App Store submission needs
    PrivacyInfo.xcprivacy. Neither shows up in a compile.
    """
    out = []
    plist = (ROOT / "Supporting/Info.plist").read_text()
    uses_biometry = [f.name for f in app_files
                     if re.search(r"\bLAContext\b|\.biometry\w*", strip_comments(text[f]))]
    if uses_biometry and "<key>NSFaceIDUsageDescription</key>" not in plist:
        out.append(f"Info.plist lacks NSFaceIDUsageDescription, used by {', '.join(sorted(set(uses_biometry)))}")
    if not (ROOT / "Pulse/PrivacyInfo.xcprivacy").exists():
        out.append("Pulse/PrivacyInfo.xcprivacy is missing")
    return out


def check_hot_reload_scope():
    """(11) Hot reload code outside its debug-only Simulator guard.

    The InjectionNext client is loaded at run time in Debug Simulator builds
    only. Loading it anywhere else would ship a code loader, so only
    Pulse/App/HotReload.swift may mention it, and only inside
    `#if DEBUG && targetEnvironment(simulator)`.
    """
    out = []
    home = ROOT / "Pulse/App/HotReload.swift"
    marker = re.compile(r"Injection(Next|Client|_BUNDLE)|iOSInjection")
    for f in app_files + core_files:
        code = strip_comments(text[f])
        if f != home:
            if marker.search(code):
                out.append(f"{f.relative_to(ROOT)} refers to the injection client; keep that in Pulse/App/HotReload.swift")
            continue
        depth, guarded = 0, []
        for lineno, line in enumerate(code.splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith("#if"):
                guarded.append(stripped == "#if DEBUG && targetEnvironment(simulator)")
            elif stripped.startswith("#else") and guarded:
                guarded[-1] = False
            elif stripped.startswith("#endif") and guarded:
                guarded.pop()
            elif marker.search(line) and not (guarded and all(guarded)):
                out.append(f"HotReload.swift:{lineno} loads injection code outside `#if DEBUG && targetEnvironment(simulator)`")
    return out


def check_async_tuples():
    """An async closure must not return a tuple from inside do/catch.

    Swift 6.4.2, optimising, hands back freed memory for it: every market
    page crashed as its chart arrived. A named struct, or the value alone,
    is safe. Tuples are refused in any such closure, do/catch or not, so
    adding error handling later can't bring the crash back.
    """
    opener = re.compile(r"(concurrentMap\(|\bTask(\.detached)?\b(\([^)]*\))? *\{|addTask)")
    literal = re.compile(r"(\breturn|\bin) \((.*)\)\s*\}?\s*$")
    for path in app_files + core_files:
        lines = strip_comments(path.read_text()).split("\n")
        for start, line in enumerate(lines):
            if not opener.search(line) or "func " in line:
                continue
            indent = len(line) - len(line.lstrip())
            for i in range(start, min(start + 80, len(lines))):
                text = lines[i]
                if i > start and text.strip() and len(text) - len(text.lstrip()) <= indent:
                    break
                found = literal.search(re.sub(r'"(\\.|[^"\\])*"', '""', text))
                if found is None:
                    continue
                depth, commas = 0, 0
                for char in found.group(2):
                    depth += (char in "([{") - (char in ")]}")
                    if depth < 0:
                        break
                    commas += char == "," and depth == 0
                if commas and depth == 0:
                    yield f"{path.name}:{i + 1}: a tuple returned from an async closure"


def check_perps_switch():
    """The App Store version has no perps: they compile only under PERPS, so
    nothing outside `#if PERPS` may name them, in code or in copy."""
    named = re.compile(r"\b\w*[Pp]erps\b|\b\w*Perps?[A-Z]\w*|\bperp\b|perp-|[Pp]erpetual|[Ll]iquidat|[Ll]everage")
    for path in app_files + core_files:
        # One entry per open #if: True while inside the PERPS side of one.
        inside = []
        for number, line in enumerate(strip_comments(path.read_text()).split("\n"), 1):
            word = line.strip()
            if word.startswith("#if"):
                inside.append(word in ("#if PERPS", "#if DEBUG && PERPS"))
            elif word.startswith("#else"):
                inside[-1] = False
            elif word.startswith("#endif"):
                inside.pop()
            elif not any(inside) and (found := named.search(line)):
                yield f"{path.name}:{number}: '{found.group(0)}' is outside #if PERPS"


def main() -> int:
    checks = [
        ("undeclared properties", check_undeclared_properties),
        ("illegal property defaults", check_property_defaults),
        ("unknown namespace members", check_namespace_members),
        ("missing PulseCore imports", check_imports),
        ("internal PulseCore members", check_core_visibility),
        ("fonts", check_fonts),
        ("self-referential locals", check_self_reference),
        ("ambiguous SDK names", check_ambiguous_names),
        ("secrets in logs", check_secret_logging),
        ("privacy declarations", check_privacy_declarations),
        ("hot reload scope", check_hot_reload_scope),
        ("tuples from async closures", check_async_tuples),
        ("perps behind the switch", check_perps_switch),
    ]
    total = 0
    for label, fn in checks:
        found = list(dict.fromkeys(fn()))
        status = f"{len(found)} issue(s)" if found else "clean"
        print(f"{label:30s} {status}")
        for item in found:
            print(f"   {item}")
        total += len(found)

    print("-" * 46)
    print(f"{len(app_files)} app files, {len(core_files)} core files, {total} issue(s)")
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
