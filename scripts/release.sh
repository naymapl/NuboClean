#!/bin/zsh
# Wydaje nową wersję na GitHubie, z sumą SHA-256 w opisie.
#
# Użycie: scripts/release.sh 0.15.0 opis.md
set -euo pipefail
VERSION="${1:?Podaj wersję, np. 0.15.0}"
NOTES="${2:?Podaj plik z opisem wydania (Markdown)}"
NOTES="${NOTES:A}"
cd "${0:A:h}/.."

[[ "$VERSION" =~ '^[0-9]+(\.[0-9]+)+$' ]] || { echo "Niepoprawny numer wersji: $VERSION"; exit 1; }
[[ -f "$NOTES" ]] || { echo "Nie ma pliku z opisem: $NOTES"; exit 1; }
OTHER=$(git status --porcelain | grep -v ' Resources/Info.plist$' || true)
[[ -z "$OTHER" ]] || { echo "Najpierw zatwierdź zmiany:"; echo "$OTHER"; exit 1; }

PLIST=Resources/Info.plist
if [[ "$(plutil -extract CFBundleShortVersionString raw $PLIST)" != "$VERSION" ]]; then
  BUILD=$(( $(plutil -extract CFBundleVersion raw $PLIST) + 1 ))
  plutil -replace CFBundleShortVersionString -string "$VERSION" $PLIST
  plutil -replace CFBundleVersion -string "$BUILD" $PLIST
fi

swift run clean-tool test
scripts/build.sh
APP=build/NuboClean.app ZIP=build/NuboClean.zip
# Z podpisem tymczasowym każda aktualizacja kasowałaby zgodę na dostęp do dysku.
SIGNED=$(codesign -dvv $APP 2>&1)   # osobno, bo „grep -q” przerywa codesign i pipefail bierze to za błąd
[[ "$SIGNED" == *"Authority=NuboClean Local Signing"* ]] || { echo "Brak certyfikatu autora w pęku kluczy."; exit 1; }
rm -f $ZIP
ditto -c -k --norsrc --keepParent $APP $ZIP
SHA=$(shasum -a 256 $ZIP | cut -d' ' -f1)

git add $PLIST
git diff --cached --quiet || git commit -m "Wersja $VERSION"
git push

BODY=$(mktemp); trap 'rm -f $BODY' EXIT
{ cat "$NOTES"; printf '\n\n---\nSHA-256: `%s`\n' "$SHA"; } > "$BODY"
gh release create "v$VERSION" $ZIP --target "$(git rev-parse HEAD)" --title "NuboClean $VERSION" --notes-file "$BODY"
rm -rf $APP   # jedna kopia na Macu, żeby Spotlight nie pokazywał dwóch
echo "Wydano NuboClean $VERSION (SHA-256 $SHA)"
