#!/usr/bin/env bash
set -euo pipefail
# Exact original Hotio host image, resolved from the previously used local tag.
image="ghcr.io/hotio/lidarr@sha256:ae0b3b14769fdfeb73fe5d9e61ebcda04edf202244bcbd6323d2fe1381154f57"
crane_sha="36c67a932f489b3f2724b64af90b599a8ef2aa7b004872597373c0ad694dc059"
root="$(cd "$(dirname "$0")/../.." && pwd)"
out="$root/ext/Lidarr/_output/net8.0"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL https://github.com/google/go-containerregistry/releases/download/v0.20.3/go-containerregistry_Linux_x86_64.tar.gz -o "$tmp/crane.tgz"
echo "$crane_sha  $tmp/crane.tgz" | sha256sum -c -
tar -xzf "$tmp/crane.tgz" -C "$tmp" crane
"$tmp/crane" export "$image" "$tmp/image.tar"
mkdir -p "$tmp/host"
tar -xf "$tmp/image.tar" -C "$tmp/host" --strip-components=2 app/bin
test -s "$tmp/host/Lidarr.Core.dll"
(cd "$tmp/host" && sha256sum -c "$root/scripts/ci/lidarr-host-sha256.txt")
# Require the complete expected file set, including unexpected-file detection.
(cd "$tmp/host" && find . -type f -printf '%P\n' | LC_ALL=C sort) > "$tmp/actual"
awk '{sub(/^[^ ]+  /, ""); print}' "$root/scripts/ci/lidarr-host-sha256.txt" | LC_ALL=C sort > "$tmp/expected"
cmp "$tmp/expected" "$tmp/actual"
mkdir -p "$out"
cp -a "$tmp/host/." "$out/"
(cd "$out" && sha256sum -c "$root/scripts/ci/lidarr-host-sha256.txt")
(cd "$out" && find . -type f -printf '%P\n' | LC_ALL=C sort) > "$tmp/output-files"
cmp "$tmp/expected" "$tmp/output-files"
