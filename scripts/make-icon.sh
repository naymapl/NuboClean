#!/bin/zsh
# Tworzy ikony z rysunku w scripts/Icon.swift: ciemną (AppIcon.icns, docs/icon.png) i jasną do wyboru w Ustawieniach (AppIconLight.icns).
set -e
cd "${0:A:h}/.."
T=$(mktemp -d); trap 'rm -rf $T' EXIT
swiftc -parse-as-library scripts/Icon.swift -o $T/make
mkdir $T/dark.iconset $T/light.iconset
$T/make $T/dark.iconset niebieskofiolet
$T/make $T/light.iconset jasna
rm $T/light.iconset/icon_512x512@2x.png   # największy rysunek zajmuje połowę pliku, a ta ikona jest dodatkiem
iconutil -c icns $T/dark.iconset -o Resources/AppIcon.icns
iconutil -c icns $T/light.iconset -o Resources/AppIconLight.icns
cp $T/dark.iconset/icon_256x256@2x.png docs/icon.png
