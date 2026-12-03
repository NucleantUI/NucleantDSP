#!/bin/bash
# Builds the documentation site for GitHub Pages: the DocC catalogs of the
# two libraries (Sources/NucleantDSP/NucleantDSP.docc and
# Sources/NucleantFM/NucleantFM.docc), each with its symbols, and the demo
# synth (Demo/), built for WebAssembly, next to them.
#
#   Scripts/build-docs.sh [output-dir]
#
# Output defaults to .build/docs-site, laid out to be served at
# https://nucleantui.github.io/NucleantDSP/ — the site's root is the
# repository's Pages path. To look at it locally:
#
#   mkdir -p /tmp/pages && ln -sfn "$PWD/.build/docs-site" /tmp/pages/NucleantDSP
#   uv run --no-project python -m http.server -d /tmp/pages 8000
#   open http://localhost:8000/NucleantDSP/
#
# HOSTING_BASE_PATH (default NucleantDSP) is that path. The synth's links in
# NucleantDSP.md and Articles/SynthDemo.md are written against it, so change
# them together. SKIP_SYNTH=1 leaves the synth out.
#
# The synth needs a swift.org toolchain and its matching WebAssembly Swift
# SDK (https://www.swift.org/documentation/articles/wasm-getting-started.html):
# SWIFT_TOOLCHAIN (default 6.3.3) names the toolchain in
# ~/Library/Developer/Toolchains. It is built by NucleantApplication's
# scripts/build_wasm_app.py, from the checkout the demo resolves, and run
# with uv. Its shaders are already compiled (Demo/Sources/Synth/Shaders).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUTPUT="$(mkdir -p "${1:-$ROOT/.build/docs-site}" && cd "${1:-$ROOT/.build/docs-site}" && pwd)"
BASE_PATH="${HOSTING_BASE_PATH:-NucleantDSP}"
GRAPHS="$ROOT/.build/symbol-graphs"
ARCHIVES="$ROOT/.build/docs-archives"

# 1. The libraries' symbol graphs: each one's own, and its extensions to
#    other modules (NucleantDSP's `then(_:)` on AudioProtocols'
#    `AudioProcessor`). The flags reach every module the build compiles, so
#    each library's graphs are picked out for its catalog.
echo "Extracting the symbols…"
rm -rf "$GRAPHS" "$ARCHIVES"
mkdir -p "$GRAPHS" "$ARCHIVES"
cd "$ROOT"
for MODULE in NucleantDSP NucleantFM; do
    swift build --target "$MODULE" \
        -Xswiftc -emit-symbol-graph \
        -Xswiftc -emit-symbol-graph-dir -Xswiftc "$GRAPHS" \
        -Xswiftc -symbol-graph-minimum-access-level -Xswiftc public
    mkdir -p "$GRAPHS-$MODULE"
    rm -f "$GRAPHS-$MODULE"/*
    cp "$GRAPHS/$MODULE.symbols.json" "$GRAPHS-$MODULE"/
    cp "$GRAPHS/$MODULE"@*.symbols.json "$GRAPHS-$MODULE"/ 2>/dev/null || true
done

# 2. Each library's catalog, converted for static hosting under
#    /$BASE_PATH/, then the two put together as one site:
#    documentation/nucleantdsp and documentation/nucleantfm.
echo "Converting the catalogs…"
for MODULE in NucleantDSP NucleantFM; do
    xcrun docc convert "$ROOT/Sources/$MODULE/$MODULE.docc" \
        --fallback-display-name "$MODULE" \
        --fallback-bundle-identifier "org.nucleantui.$MODULE" \
        --additional-symbol-graph-dir "$GRAPHS-$MODULE" \
        --transform-for-static-hosting \
        --hosting-base-path "$BASE_PATH" \
        --output-path "$ARCHIVES/$MODULE.doccarchive"
done
rm -rf "$OUTPUT"
xcrun docc merge "$ARCHIVES/NucleantDSP.doccarchive" "$ARCHIVES/NucleantFM.doccarchive" \
    --synthesized-landing-page-name NucleantDSP \
    --output-path "$OUTPUT"

# The site's root opens the documentation rather than DocC's empty route.
cat > "$OUTPUT/index.html" <<EOF
<!DOCTYPE html>
<meta charset="utf-8">
<title>NucleantDSP</title>
<meta http-equiv="refresh" content="0; url=/$BASE_PATH/documentation/nucleantdsp/">
<link rel="canonical" href="/$BASE_PATH/documentation/nucleantdsp/">
<a href="/$BASE_PATH/documentation/nucleantdsp/">NucleantDSP documentation</a>
EOF
touch "$OUTPUT/.nojekyll"

# 3. The synth, served at /$BASE_PATH/synth/.
if [ "${SKIP_SYNTH:-0}" != "1" ]; then
    echo "Building the synth for WebAssembly…"
    SWIFT="$HOME/Library/Developer/Toolchains/swift-${SWIFT_TOOLCHAIN:-6.3.3}-RELEASE.xctoolchain/usr/bin/swift"
    DEMO="$ROOT/Demo"
    WASM_SCRATCH="$DEMO/.build/wasm"
    # The checkouts the wasm build uses, so the build script and the page
    # runtime come from the NucleantApplication the demo resolves.
    WASM_BUILD=1 "$SWIFT" package resolve --package-path "$DEMO" --scratch-path "$WASM_SCRATCH"
    uv run --no-project python "$WASM_SCRATCH/checkouts/NucleantApplication/scripts/build_wasm_app.py" \
        Synth --package-path "$DEMO" --release --output "$OUTPUT/synth"
    # GitHub Pages serves .wasm uncompressed; the page runtime inflates a
    # module whose URL ends in .gz.
    gzip -9 -f "$OUTPUT/synth/Synth.wasm"
    sed -i '' 's|\./Synth\.wasm|./Synth.wasm.gz|' "$OUTPUT/synth/index.html"
fi

echo "Documentation site: $OUTPUT"
