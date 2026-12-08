#!/usr/bin/env bash
# Build the test firmware for a system and boot it in QEMU.
#
# usage: test.sh <board> <system source dir> <system artifact .tar.gz>
set -euo pipefail

board=$1
export SYSTEM_PATH=$(realpath "$2")
artifact=$(realpath "$3")
cd "$(dirname "$0")"

case $board in
  rpi | rpi3 | bananapi_m1) arch=armhf ;;
  x86_64 | x86_64_uefi) arch=x86_64 ;;
  *) arch=aarch64 ;;
esac

line=$(grep -- "-$arch.tar.gz" alpine.sha256)
file=${line##* }
version=$(cut -d- -f3 <<<"$file")
overlay=rootfs_overlay/usr/share/smoke_test
rm -rf _build system "$overlay"
mkdir -p system "$overlay"
curl -fsSLO "https://dl-cdn.alpinelinux.org/alpine/v${version%.*}/releases/$arch/$file"
sha256sum -c - <<<"$line"
mv "$file" "$overlay/rootfs.tar.gz"
tar xzf "$artifact" -C system --strip-components 1

export NERVES_SYSTEM=$PWD/system MIX_TARGET=$board MIX_ENV=prod
mix deps.get
mix firmware
cp "_build/${board}_prod/nerves/images/smoke_test.fw" system/

docker build -t smoke-test .
kvm=()
if [[ -e /dev/kvm ]]; then kvm=(--device /dev/kvm); fi
container=$(docker create ${kvm[@]+"${kvm[@]}"} -e SMOKE_TEST_TIMEOUT="${SMOKE_TEST_TIMEOUT:-1500}" smoke-test \
  "$board" /system/images /system/smoke_test.fw)
trap 'docker rm -f "$container" >/dev/null' EXIT
docker cp -q system "$container:/system"
docker start -a "$container"
