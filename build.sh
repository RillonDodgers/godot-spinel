#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
exec 9>build/build.lock
# Lock the inherited descriptor for the lifetime of this shell (also on macOS).
python3 -S -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX)'

if [[ ! -s build/extension_api.json || mise.toml -nt build/extension_api.json ]]; then
    (cd build && mise exec -- godot --headless --dump-extension-api)
fi
if [[ ${1:-} == --coverage ]]; then
    python3 -B src/generate.py --coverage
    exit 0
fi

arch=$(uname -m)
case "$(uname -s)-$arch" in
    Darwin-arm64)
        platform=macos
        library=libgame.dylib
        make_cmd=gmake
        ;;
    Linux-x86_64)
        platform=linux
        library=libgame.so
        make_cmd=make
        ;;
    *) echo "Unsupported host: $(uname -sm)" >&2; exit 1 ;;
esac

# Pin the official bindings to a revision with a Godot 4.8 API.
revision=7d69bf214ce5f4bd2a75ce9047f606bdd536e679
cpp=build/cpp
configuration=template_debug
if [[ " $* " == *" --export "* ]]; then
    [[ "$platform" == macos && $# == 1 ]] || { echo "Use --export alone on macOS arm64" >&2; exit 1; }
    configuration=template_release
    library=.export/$library
    mkdir -p demo/addons/godot_spinel/.export
fi
archive="$cpp/bin/libgodot-cpp.$platform.$configuration.$arch.a"
if [[ ! -d "$cpp" ]]; then
    if command -v gh >/dev/null; then
        gh api "repos/godotengine/godot-cpp/tarball/$revision" >build/cpp.tar.gz
        staging=$(mktemp -d build/cpp.XXXXXX)
        tar -xzf build/cpp.tar.gz --strip-components=1 -C "$staging"
        echo "$revision" >"$staging/.revision"
        mv "$staging" "$cpp"
        rm build/cpp.tar.gz
    else
        git init -q "$cpp"
        git -C "$cpp" fetch --depth=1 https://github.com/godotengine/godot-cpp.git "$revision"
        git -C "$cpp" checkout -q --detach FETCH_HEAD
    fi
fi
if [[ -d "$cpp/.git" ]]; then
    actual=$(git -C "$cpp" rev-parse HEAD)
else
    actual=$(cat "$cpp/.revision")
fi
if [[ "$actual" != "$revision" ]]; then
    echo "Expected godot-cpp $revision in $cpp" >&2
    exit 1
fi
python3 -S -B src/generate.py --profile
# Debug and release share generated headers but have separate archives.
profile="$PWD/build/profile.json"
if [[ ! -f "$archive" ]] || ! cmp -s "$profile" "$archive.profile" || ! cmp -s "$profile" "$cpp/.active-profile"; then
    rm -f "$cpp/.active-profile"
    (cd "$cpp"; mise x uv@0.14.0 -- uvx --from scons==4.11.1 scons -j8 \
        arch="$arch" api_version=4.8 build_profile="$profile" target="$configuration")
    cp "$profile" "$archive.profile"
    cp "$profile" "$cpp/.active-profile"
fi
rt="$PWD/build/runtime"
if [[ ! -f "$rt/lib/libspinel_rt_pic.a" ]]; then
    source_dir=${SPINEL_SRC:-$HOME/Downloads/spinel-2026.12.22.1}
    if [[ -z ${SPINEL_SRC:-} && ! -d "$source_dir" && -d ../spinel ]]; then
        source_dir=../spinel
    fi
    mkdir -p "$rt"
    cp -a "$source_dir"/{Makefile,*.mk,mk,lib,tools,src} "$rt/"
    "$make_cmd" -C "$rt" -j4 lib/libspinel_rt_pic.a
fi
# Load the native class at startup even on the first editor import.
# Leave any existing Godot extension list under the editor's control.
if [[ ! -e demo/.godot/extension_list.cfg ]]; then
    mkdir -p demo/.godot
    echo 'res://addons/godot_spinel/spinel.gdextension' >demo/.godot/extension_list.cfg
fi
target=demo/addons/godot_spinel/$library
python3 -S -B src/build_native.py "$archive" "$target" "$@"
