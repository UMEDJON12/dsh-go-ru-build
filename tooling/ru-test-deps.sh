#!/usr/bin/env bash
set -euo pipefail
packages=(fonts-noto-cjk fonts-noto-cjk-extra "$@")
# A slow regional mirror can spend an entire job on the 145 MB extra fonts.
# Bound only downloads, never interrupt dpkg while it is installing.
if ! sudo timeout 120 apt-get update -qq ||
   ! sudo timeout 150 apt-get install --download-only -y --no-install-recommends "${packages[@]}"; then
  . /etc/os-release
  mirror="$RUNNER_TEMP/ubuntu-fonts.list"
  echo "deb https://archive.ubuntu.com/ubuntu $VERSION_CODENAME main universe" > "$mirror"
  opts=(-o "Dir::Etc::sourcelist=$mirror" -o 'Dir::Etc::sourceparts=-' -o 'APT::Get::List-Cleanup=0')
  sudo apt-get "${opts[@]}" update -qq
  sudo apt-get "${opts[@]}" install -y --no-install-recommends "${packages[@]}"
else
  sudo apt-get install -y --no-install-recommends "${packages[@]}"
fi
