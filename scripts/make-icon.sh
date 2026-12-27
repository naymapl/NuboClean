#!/bin/zsh
# Tworzy Resources/AppIcon.icns i docs/icon.png z rysunku w scripts/Icon.swift.
# make-icon.sh [jasna|fiolet|niebieskofiolet], domyślnie niebieskofiolet (ta jest w programie).
set -e
cd "${0:A:h}/.."
T=$(mktemp -d); trap 'rm -rf $T' EXIT
swiftc -parse-as-library scripts/Icon.swift -o $T/make
mkdir $T/AppIcon.iconset
$T/make $T/AppIcon.iconset ${1:-niebieskofiolet}
iconutil -c icns $T/AppIcon.iconset -o Resources/AppIcon.icns
cp $T/AppIcon.iconset/icon_256x256@2x.png docs/icon.png
