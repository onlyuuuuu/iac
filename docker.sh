#!/bin/bash
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Please run this script as root or with sudo."
  exit 1
fi

curl -fsSL https://get.docker.com | sudo sh
usermod -aG docker $USER
apt install -y uidmap
dockerd-rootless-setuptool.sh install --force
