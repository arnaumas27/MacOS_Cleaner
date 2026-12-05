#!/usr/bin/env python3
"""Traduccions de Neteja.

  python3 Tools/strings.py            genera Resources/<idioma>.lproj/Localizable.strings a partir de
                                      Localization/strings.txt i falla si hi falta alguna traducció
  python3 Tools/strings.py --check    només comprova (no escriu res)
  python3 Tools/strings.py --keys     llista les claus que fa servir el codi
  python3 Tools/strings.py --audit    llista literals del codi que potser no es tradueixen

La clau de cada text és la versió catalana. Localization/strings.txt té un bloc per text:

    ca: Resum
    en: Overview
    es: Resumen
    ...

separat per una línia en blanc. Els valors es poden escriure amb %@ / %ld com al codi, o amb %1$@, %2$@ per canviar l'ordre.
"""
import os, re, sys, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = os.path.join(ROOT, "Sources", "Neteja")
TABLE = os.path.join(ROOT, "Localization", "strings.txt")
RESOURCES = os.path.join(ROOT, "Resources")
LANGS = ["en", "ca", "es", "fr", "de", "it", "pt"]

LIT = r'"((?:[^"\\\n]|\\.)*)"'
# Literals que SwiftUI tradueix sol (LocalizedStringKey) i crides a L()/P().
CONTEXTS = [
    r'\bL\(' + LIT,
    r'\bP\(' + LIT + r'\s*,\s*' + LIT,
    r'\b(?:Text|Button|Label|Section|Toggle|Picker|TextField|Menu|CommandMenu|WindowGroup|Link)\(' + LIT,
    r'\.(?:help|navigationTitle|confirmationDialog|alert)\(' + LIT,
]

def unescape(s):
    return s.encode("latin-1", "backslashreplace").decode("unicode_escape") if "\\" in s else s

def source_files():
    return sorted(glob.glob(os.path.join(SOURCES, "**", "*.swift"), recursive=True))

def code_keys():
    keys = {}
    for path in source_files():
        text = open(path, encoding="utf-8").read()
        for pattern in CONTEXTS:
            for m in re.finditer(pattern, text):
                for raw in m.groups():
                    if raw is None or "\\(" in raw or not re.search(r"[A-Za-zÀ-ÿ]", raw):
                        continue
                    key = raw.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")
                    keys.setdefault(key, os.path.relpath(path, ROOT))
    # "Neteja" és també el nom de l'app: al codi, el títol de la finestra va amb Text(verbatim:).
    pass
    return keys

def read_table():
    table, block = {}, {}
    def flush():
        if block:
            if "ca" not in block:
                sys.exit(f"strings.txt: bloc sense «ca:» → {block}")
            table[block["ca"]] = dict(block)
    for line in open(TABLE, encoding="utf-8").read().split("\n"):
        if line.startswith("#"):
            continue
        if not line.strip():
            flush(); block = {}
            continue
        m = re.match(r"^([a-z]{2}):\s?(.*)$", line)
        if not m:
            sys.exit(f"strings.txt: línia no vàlida: {line!r}")
        block[m.group(1)] = m.group(2).replace("\\n", "\n")
    flush()
    return table

def spec(s):
    return sorted(re.sub(r"%\d\$", "%", x) for x in re.findall(r"%(?:\d\$)?(?:@|ld|lld|d|%)", s))

def check(keys, table):
    problems = []
    for key in sorted(keys):
        row = table.get(key)
        for lang in LANGS:
            if lang == "ca":
                continue
            value = row.get(lang) if row else None
            if not value:
                problems.append(f"[{lang}] falta: {key!r}  ({keys[key]})")
            elif spec(value) != spec(key):
                problems.append(f"[{lang}] els %@/%ld no coincideixen: {key!r} → {value!r}")
    unused = [k for k in table if k not in keys]
    return problems, unused

def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")

def write(keys, table):
    for lang in LANGS:
        folder = os.path.join(RESOURCES, f"{lang}.lproj")
        os.makedirs(folder, exist_ok=True)
        lines = ["/* Generat per Tools/strings.py a partir de Localization/strings.txt. No l'editis a mà. */", ""]
        for key in sorted(keys):
            value = key if lang == "ca" else table[key][lang]
            lines.append(f'"{esc(key)}" = "{esc(value)}";')
        open(os.path.join(folder, "Localizable.strings"), "w", encoding="utf-8").write("\n".join(lines) + "\n")

def audit():
    skip = re.compile(r'systemImage|systemName|symbol:|fallback:|forKey|hasPrefix|hasSuffix|pathExtension|appendingPathComponent|'
                      r'Shell\.|NSAppleScript|URL\(|Location\(folder|identifier|DispatchQueue|sysctl|\["|^\s*//|///')
    for path in source_files():
        for n, line in enumerate(open(path, encoding="utf-8"), 1):
            if skip.search(line):
                continue
            covered = set()
            for pattern in CONTEXTS:
                for m in re.finditer(pattern, line):
                    covered.update(g for g in m.groups() if g)
            for m in re.finditer(LIT, line):
                lit = m.group(1)
                if lit in covered or not re.search(r"[a-zà-ÿ]{3,}", lit) or re.fullmatch(r"[\w./~:#-]*", lit):
                    continue
                print(f"{os.path.relpath(path, ROOT)}:{n}: {lit}")

if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else ""
    keys = code_keys()
    if arg == "--keys":
        for k in sorted(keys): print(k)
        sys.exit(0)
    if arg == "--audit":
        audit(); sys.exit(0)
    table = read_table() if os.path.exists(TABLE) else {}
    problems, unused = check(keys, table)
    for u in unused:
        print(f"(no es fa servir) {u!r}")
    if problems:
        print("\n".join(problems))
        print(f"✗ Falten {len(problems)} traduccions.")
        sys.exit(1)
    if arg != "--check":
        write(keys, table)
    print(f"✓ {len(keys)} textos traduïts a {', '.join(LANGS)}.")
