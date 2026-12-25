#!/usr/bin/env python3
"""Checks that every text in the interface has a Turkish translation, and that none is left over."""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
literal = r'"((?:[^"\\]|\\.)*)"'
patterns = [
    r'String\(localized: ' + literal,
    r'(?:Text|Button|Label|Toggle|Picker|Section|Card|languagePicker|LabeledContent|TextField|chip|Menu)\(\s*' + literal,
    r'(?:title|detail): ' + literal, r'prompt: Text\(' + literal,
    r'(?:help|accessibilityLabel)\(' + literal, r'hint\("[^"]*", ' + literal,
    r'case \.\w+: ' + literal + r'\n',
]
used = {}
for path in (root / "Sources/OpenGrammar").rglob("*.swift"):
    if path.parent.name == "Debug":
        continue
    source = path.read_text()
    for pattern in patterns:
        for match in re.finditer(pattern, source):
            text = match.group(1)
            line = source[source.rfind("\n", 0, match.start()) + 1:match.start()]
            if not re.search(r"[A-Za-z]{2}", text) or "systemImage" in line or re.fullmatch(r"[a-z0-9.]+", text):
                continue
            key = re.sub(r"\\\((?:[^()]|\([^()]*\))*\)", "%@", text)
            if not key.replace("%@", "").strip():
                continue  # Only joins other texts, so there is nothing to translate.
            used[key.replace("%@ corrections", "%lld corrections")] = path.name

strings = (root / "Resources/tr.lproj/Localizable.strings").read_text()
translated = set(re.findall(r'^"((?:[^"\\]|\\.)*)" = ', strings, re.M))
ignored = {"OpenGrammar", "com"}
missing = {k: v for k, v in used.items() if k not in translated and k not in ignored}
unused = translated - set(used)
for key, name in sorted(missing.items()):
    print(f"missing: {key!r} ({name})")
for key in sorted(unused):
    print(f"unused:  {key!r}")
sys.exit(1 if missing or unused else 0)
