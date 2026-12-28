#!/bin/sh
# Builds ./logo-lab in the container image that the installer's build.sh makes.
set -eu
cd "$(dirname "$0")"
podman run --rm --network host -v "$PWD:/src" -v "$(dirname "$(readlink -f "$(command -v blood)")"):/blood:ro" -w /src -e BLOOD_CPU=generic \
    sleex-gui-build sh -c '/blood/blood pkg fetch && /blood/blood build logolab.main -o logo-lab'
