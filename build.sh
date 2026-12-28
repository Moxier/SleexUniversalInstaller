#!/bin/sh
# Tests and builds both interfaces. Needs blood 0.0.25, clang 16+ and podman.
#   bin/sleex-tui  one static file, runs on any x86_64 Linux
#   bin/sleex-gui  uses the system's own graphics libraries, glibc 2.35 or newer
set -eu
cd "$(dirname "$0")"
blood pkg fetch
blood test --all-reaching
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

podman run --rm --network host -v "$root:/out" docker.io/library/alpine:3.23 \
    sh -c 'apk add -q musl-dev gcc linux-headers && cp -r /usr/include /usr/lib /out/'
BLOOD_CPU=generic BLOOD_MUSL_SYSROOT=$root blood build sleextui.main --target x86_64-unknown-linux-musl -o bin/sleex-tui

# Debian 12 is old enough for its glibc to be everywhere and new enough for Clang 19.
podman build -q --network host -t sleex-gui-build - <<'IMAGE'
FROM docker.io/library/debian:12
RUN apt-get update -q && apt-get install -yq --no-install-recommends clang-19 lld-19 git ca-certificates curl unzip \
    libwayland-dev libxkbcommon-dev libxcb1-dev libxcb-randr0-dev libharfbuzz-dev libfreetype-dev libfontconfig-dev \
 && ln -s /usr/bin/clang-19 /usr/local/bin/clang && ln -s /usr/bin/ld.lld-19 /usr/local/bin/ld.lld
# Only the static library stays, so the renderer ends up inside the program.
RUN curl -fsSLo /tmp/wgpu.zip https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip \
 && echo "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a  /tmp/wgpu.zip" | sha256sum -c \
 && unzip -q /tmp/wgpu.zip 'include/*' lib/libwgpu_native.a -d /usr/local && rm /tmp/wgpu.zip
IMAGE
# NO_RELR: packed relocations would need glibc 2.36 and lock out Ubuntu 22.04 and Mint 21.
podman run --rm --network host -v "$PWD:/src" -v "$(dirname "$(readlink -f "$(command -v blood)")"):/blood:ro" \
    -w /src -e BLOOD_CPU=generic -e BLOOD_NO_RELR=1 sleex-gui-build sh -c '/blood/blood pkg fetch && /blood/blood build sleexgui.main -o bin/sleex-gui'
