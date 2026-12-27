#!/bin/zsh
# Buduje build/NuboClean.app. Wystarczą Command Line Tools.
# Jeśli w pęku kluczy jest certyfikat „NuboClean Local Signing”, macOS pamięta zgody między
# wersjami. Bez niego podpis jest tymczasowy i po przebudowie zgodę trzeba dać od nowa.
# Z opcją --install zastępuje kopię w /Applications.
set -e
cd "${0:A:h}/.."
IDENTITY="NuboClean Local Signing"
security find-certificate -c "$IDENTITY" >/dev/null 2>&1 || IDENTITY="-"
swift build -c release --arch arm64 --product NuboClean
APP=build/NuboClean.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/pl.lproj"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
echo '"CFBundleDisplayName" = "NuboClean";' > "$APP/Contents/Resources/pl.lproj/InfoPlist.strings"
cp "$(swift build -c release --arch arm64 --show-bin-path)/NuboClean" "$APP/Contents/MacOS/"
strip -x "$APP/Contents/MacOS/NuboClean"
# Swift Package Manager wpisuje jako SDK najstarszy obsługiwany system, a po tym macOS
# wybiera wygląd okien. Wpisujemy prawdziwe SDK, żeby program wyglądał jak na bieżącym macOS.
BIN="$APP/Contents/MacOS/NuboClean"
vtool -set-build-version macos 14.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace -output "$BIN.new" "$BIN" 2>/dev/null
mv "$BIN.new" "$BIN"
chmod +x "$BIN"
codesign --force --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Gotowe: $PWD/$APP ($(du -sh "$APP" | cut -f1 | tr -d ' '))"

if [[ "$1" == "--install" ]]; then
  if pgrep -x NuboClean >/dev/null; then echo "Najpierw zamknij NuboClean."; exit 1; fi
  rm -rf /Applications/NuboClean.app
  ditto "$APP" /Applications/NuboClean.app
  codesign --verify --strict /Applications/NuboClean.app
  rm -rf "$APP"   # jedna kopia, żeby Spotlight i Launchpad nie pokazywały dwóch
  echo "Zainstalowano w /Applications."
fi
