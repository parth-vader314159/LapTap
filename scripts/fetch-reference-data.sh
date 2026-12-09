#!/bin/sh
# Downloads the reference project's 60 recorded taps (LidTap by Yemcube, LidTap License) for local
# benchmarking. It is third-party data: kept out of this repository, used only on your machine.
set -eu
cd "$(dirname "$0")/.."
mkdir -p data/reference
curl -fsSL -o data/reference/dataset_2x2.json \
  https://raw.githubusercontent.com/yemcube/lidtap/main/LidTapApp/Tests/Fixtures/dataset_2x2.json
echo "Saved data/reference/dataset_2x2.json"
