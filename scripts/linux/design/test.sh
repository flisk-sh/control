#!/bin/sh
# Builds the design computer (about 3 GB, a few minutes the first time) and tests it. Needs Docker. Exit 0: it worked.
set -e
cd "$(dirname "$0")/.."
docker build -q -t flisk-design -f design/Dockerfile . >/dev/null
docker run --rm flisk-design sh /opt/flisk/check.sh
