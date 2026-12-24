#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
exec 9>build/build.lock
flock 9

# Pin the official bindings to a revision with a Godot 4.8 API.
revision=7d69bf214ce5f4bd2a75ce9047f606bdd536e679
cpp=build/cpp
archive="$cpp/bin/libgodot-cpp.linux.template_debug.x86_64.a"
if [[ ! -d "$cpp/.git" ]]; then
    git init -q "$cpp"
fi
if ! git -C "$cpp" rev-parse --verify HEAD >/dev/null 2>&1; then
    git -C "$cpp" fetch --depth=1 https://github.com/godotengine/godot-cpp.git "$revision"
    git -C "$cpp" checkout -q --detach FETCH_HEAD
fi
if [[ "$(git -C "$cpp" rev-parse HEAD)" != "$revision" ]]; then
    echo "Expected godot-cpp $revision in $cpp" >&2
    exit 1
fi
if [[ ! -f "$archive" || src/profile.json -nt "$archive" ]]; then
    (cd "$cpp"; mise x uv@0.14.0 -- uvx --from scons==4.11.1 scons -j8 \
        api_version=4.8 build_profile=../../src/profile.json target=template_debug)
fi
rt="$PWD/build/runtime"
if [[ ! -f "$rt/lib/libspinel_rt_pic.a" ]]; then
    source_dir=${SPINEL_SRC:-$HOME/Downloads/spinel-2026.12.22.1}
    mkdir -p "$rt"
    cp -a "$source_dir"/{Makefile,*.mk,mk,lib,tools,src} "$rt/"
    make -C "$rt" -j4 lib/libspinel_rt_pic.a
fi
# Load the native class at startup even on the first editor import.
# Leave any existing Godot extension list under the editor's control.
if [[ ! -e demo/.godot/extension_list.cfg ]]; then
    mkdir -p demo/.godot
    echo 'res://addons/godot_spinel/spinel.gdextension' >demo/.godot/extension_list.cfg
fi
target=demo/addons/godot_spinel/libgame.so
if [[ ! -s build/extension_api.json || mise.toml -nt build/extension_api.json ]]; then
    (cd build && mise exec -- godot --headless --dump-extension-api)
fi
python3 -B src/generate.py
if [[ ! -f build/ruby.o || src/ruby.cpp -nt build/ruby.o ||
      build/bindings.inc -nt build/ruby.o || build/scripts.inc -nt build/ruby.o ||
      "$archive" -nt build/ruby.o || build.sh -nt build/ruby.o ]]; then
    g++ -std=c++17 -O2 -fPIC -fvisibility=hidden -DDEBUG_ENABLED -DDEBUG_METHODS_ENABLED \
        -I"$cpp/gen/include" -I"$cpp/include" -I"$cpp/gdextension" -Ibuild \
        -c src/ruby.cpp -o build/ruby.o
fi
if [[ -f "$target" && "$target" -nt build/ruby.o && "$target" -nt src/runtime.c &&
      "$target" -nt build/bindings.rb && "$target" -nt src/game.rb && "$target" -nt build/entry.rb &&
      "$target" -nt "$rt/lib/libspinel_rt_pic.a" &&
      "$target" -nt build/ruby-sources.sha256 ]]; then
    exit 0
fi
spinel build/entry.rb -c -o build/game.c --ext-init game_init --ext-entry Game.dispatch --print-build >build/flags
mapfile -t flags < <(awk '$1=="cflag" || $1=="define" {print $2}' build/flags)
for name in src/runtime build/game; do
    cc -O2 -fPIC "${flags[@]}" -Ibuild -I"$rt/lib" -I"$rt/lib/regexp" \
        -c "$name.c" -o "build/${name##*/}.o"
done
g++ -shared -Wl,-z,defs build/{ruby,runtime,game}.o "$archive" "$rt/lib/libspinel_rt_pic.a" -lm -o build/libgame.so
# Replace atomically while the editor keeps its existing mapping.
mv build/libgame.so "$target"
