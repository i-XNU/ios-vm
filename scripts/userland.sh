#!/usr/bin/env bash

set -Eeuo pipefail

[[ $# -ne 3 ]] && { echo "Usage: $ userland.sh <iPhone-ID>" \
                         "<iOS-version> <extracted-dir>" >&2; exit 1; }

IPHONE=$1
IOS_VERSION=$2
FIRMWARE=$3

# Ad-hoc sign the compiled Bash executable without a signing certificate.
# Assign an iOS version specific signing identifier and overwrite the
# original executable with the signed version.
ipsw --no-color macho sign --ad-hoc --id org.qemu.$IOS_VERSION-bash --overwrite build/bash-build/bash

cmp -s build/bash-build/bash $FIRMWARE/bash || cp build/bash-build/bash $FIRMWARE/bash

echo "Successfully compiled a userland for $IPHONE on iOS $IOS_VERSION at $FIRMWARE"
