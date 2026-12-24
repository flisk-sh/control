#!/bin/sh
# Builds the small Linux computer and drives a real program on it. Needs Docker. Exit 0: it worked.
set -e
cd "$(dirname "$0")"
docker build -q -t flisk-control-linux-test . >/dev/null
docker run --rm flisk-control-linux-test
