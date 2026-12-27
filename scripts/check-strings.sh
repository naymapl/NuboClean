#!/bin/zsh
# Sprawdza, czy każdy tekst z kodu ma angielskie tłumaczenie, i odświeża plik polski.
set -euo pipefail
cd "${0:A:h}/.."
KEYS=$PWD/.build/strings
rm -rf "$KEYS" .build/strings-build; mkdir -p "$KEYS"
swift build --scratch-path .build/strings-build --product NuboClean -Xswiftc -emit-localized-strings \
  -Xswiftc -emit-localized-strings-path -Xswiftc "$KEYS" >/dev/null
python3 - "$KEYS" <<'PY'
import glob, json, plistlib, re, subprocess, sys
used = {e["key"] for f in glob.glob(sys.argv[1] + "/*.stringsdata")
        for table in json.load(open(f)).get("tables", {}).values() for e in table}
for f in glob.glob("Sources/NuboClean/*.swift"):   # formy odmiany składa funkcja plural
    used |= {"|".join(m) for m in re.findall(r'plural\([^"]*?"([^"]+)", "([^"]+)", "([^"]+)"\)', open(f).read())}
used = {k for k in used if re.search(r"[^\W\d_]", re.sub(r"%(lld|@)", "", k)) and k not in ("NuboClean", "OK")}   # to samo w obu językach
raw = subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", "Resources/en.lproj/Localizable.strings"])
english = plistlib.loads(raw)
spec = lambda t: sorted(re.findall(r"%(?:lld|@)", t))
problems = [f"brak tłumaczenia: {k}" for k in sorted(used - set(english))]
problems += [f"nieużywane: {k}" for k in sorted(set(english) - used)]
problems += [f"inne wstawki: {k}" for k in sorted(used & set(english)) if spec(k) != spec(english[k])]
if not used or problems:
    sys.exit("\n".join(problems) or "Nie znaleziono tekstów.")
quote = lambda t: '"' + t.replace("\\", "\\\\").replace('"', '\\"') + '"'
with open("Resources/pl.lproj/Localizable.strings", "w") as out:
    out.write("/* Generowane przez scripts/check-strings.sh. */\n")
    out.writelines(f"{quote(k)} = {quote(k)};\n" for k in sorted(used))
print(f"Tłumaczenia kompletne: {len(used)}")
PY
