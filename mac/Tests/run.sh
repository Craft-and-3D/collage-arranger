#!/bin/zsh
# Builds and runs the tests (no Xcode project).
set -euo pipefail
cd "${0:A:h}/.."
mkdir -p build
swiftc -O -swift-version 5 -o build/collage-tests Tests/main.swift Sources/Core/*.swift Sources/IO/*.swift Sources/Render/*.swift Sources/App/TextEditor.swift
python3 ../tools/make-album.py build/Album.collage
python3 ../tools/make-languages.py build/Languages.collage
python3 ../tools/make-directions.py build/Directions.collage
python3 ../tools/make-borders.py build/Borders.collage
build/collage-tests "$PWD/.." "$PWD/../fixtures/web.collage" "$PWD/build/Album.collage" "$PWD/build/Languages.collage" "$PWD/build/Directions.collage" "$PWD/build/Borders.collage"
