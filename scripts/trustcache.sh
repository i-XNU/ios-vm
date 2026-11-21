#!/usr/bin/env bash

set -Eeuo pipefail

[[ $# -ne 3 ]] && { echo "Usage: $ trustcache.sh <iPhone-line>" \
                         "<iOS-version> <extracted-dir>" >&2; exit 1; }

IPHONE_ID=$1
IOS_VERSION=$2
FIRMWARE=$3

EMSG="error:"

case $IPHONE_ID,$IOS_VERSION in
  # iPhone X; iOS 11.1
  iPhone10,3,11.1|\
  iPhone10,6,11.1)
    RAMDISK=058-84556-096
    CACHE_ID=iphone10b
  ;;
  # iPhone XS; iOS 12.0.
  iPhone11,2,12.0)
    RAMDISK=048-15811-206
    CACHE_ID=iphone11
  ;;
  # iPhone XS Max; iOS 12.0, iPhone XS Max (China); iOS 12.0
  iPhone11,6,12.0|iPhone11,4,12.0)
    RAMDISK=048-15811-206
    CACHE_ID=iphone11
  ;;
  # iPhone 11; iOS 13.0.
  iPhone12,1,13.0)
    RAMDISK=048-96113-001
    CACHE_ID=iphone12b
  ;;
  # iPhone 11 Pro, iPhone 11 Pro Max; iOS 13.0.
  iPhone12,3,13.0|iPhone12,5,13.0)
    RAMDISK=048-96113-001
    CACHE_ID=iphone12
  ;;
  # iPhone 12 Mini, iPhone 12, iPhone 12 Pro, iPhone 12 Pro Max; iOS 14.1.
  iPhone13,1,14.1|iPhone13,2,14.1|iPhone13,3,14.1|iPhone13,4,14.1)
    RAMDISK=038-70146-081
    CACHE_ID=iphone13
  ;;
  # iPhone 13 Mini, iPhone 13, iPhone 13 Pro, iPhone 13 Pro Max; iOS 15.0.
  iPhone14,4,15.0|iPhone14,5,15.0|iPhone14,2,15.0|iPhone14,3,15.0)
    RAMDISK=038-42528-639
    CACHE_ID=iphone14
  ;;
  # iPhone 14, iPhone 14 Plus; iOS 16.0.
  iPhone14,7,16.0|iPhone14,8,16.0)
    RAMDISK=098-08840-001
    CACHE_ID=iphone14b
  ;;
  # iPhone 14 Pro, iPhone 14 Pro Max; iOS 16.0.
  iPhone15,2,16.0|iPhone15,3,16.0)
    RAMDISK=098-08840-001
    CACHE_ID=iphone15
  ;;
  # iPhone 15, iPhone 15 Plus; iOS 17.0.2
  iPhone15,4,17.0.2|iPhone15,5,17.0.2)
    RAMDISK=078-28142-722
    CACHE_ID=iphone15b
    SPTM_ID=t8120
  ;;
  # iPhone 15 Pro, iPhone 15 Pro Max; iOS 17.0.2
  iPhone16,1,17.0.2|iPhone16,2,17.0.2)
    RAMDISK=078-28142-722
    CACHE_ID=iphone16
    SPTM_ID=t8122
  ;;
  # iPhone 16, iPhone 16 Plus, iPhone 16 Pro, iPhone 16 Pro Max; iOS 18.0
  iPhone17,3,18.0|iPhone17,4,18.0|iPhone17,1,18.0|iPhone17,2,18.0)
    RAMDISK=044-37483-002
    CACHE_ID=iphone17
    SPTM_ID=t8140
  ;;
  # iPhone Air; iOS 26.0
  iPhone18,4,26.0)
    RAMDISK=090-88917-698
    CACHE_ID=d23
    SPTM_ID=t8150
  ;;
  # iPhone 17; iOS 26.0
  iPhone18,3,26.0)
    RAMDISK=090-88917-698
    CACHE_ID=v57
    SPTM_ID=t8150
  ;;
  # iPhone 17 Pro; iOS 26.0
  iPhone18,1,26.0)
    RAMDISK=090-88917-698
    CACHE_ID=v53
    SPTM_ID=t8150
  ;;
  # iPhone 17 Pro Max; iOS 26.0
  iPhone18,2,26.0)
    RAMDISK=090-88917-698
    CACHE_ID=v54
    SPTM_ID=t8150
  ;;
  # iPhone 18 Pro; iOS 27.0
  iPhone19,2,27.0)
    RAMDISK=094-72340-463
    CACHE_ID=v6x-pandia
    SPTM_ID=t8160
  ;;
  # iPhone 18 Pro Max (US); iOS 27.0
  iPhone19,3,27.0)
    RAMDISK=094-72340-463
    CACHE_ID=v64
    SPTM_ID=t8160
  ;;
  # iPhone 18 Pro Max; iOS 27.0
  iPhone19,7,27.0)
    RAMDISK=094-72340-463
    CACHE_ID=v6x-pandia
    SPTM_ID=t8160
  ;;
  *)
    echo "$EMSG Unrecognized ID or version: $IPHONE_ID $IOS_VERSION" >&2; exit 1;
  ;;
esac

FIRMWARE="${FIRMWARE%/}"

# Read the Mach-O code signature of the signed Bash executable.
# Extract the first 40 hexadecimal characters (20 bytes) of the CodeDirectory
# hash.
# Convert the hash to uppercase for basenc compatibility.
CDHASH=$(ipsw --no-color macho info --sig build/bash-build/bash |
  awk '/CDHash:/ {print toupper(substr($2,1,40))}')

# Extract the raw binary trust cache from its original IM4P container.
# This contains the trusted executable hashes associated with the restore
# ramdisk.
ipsw img4 im4p extract --output "$FIRMWARE/restore.trustcache" \
  "$FIRMWARE/Firmware/$RAMDISK.dmg.trustcache"

# Construct a new binary trust cache containing the original entries
# and an additional entry for our signed Bash executable.
#
# The version 1 trust cache header consists of 24 bytes.
#   Bytes  0-3   Version number (4 bytes).
#   Bytes  4-19  UUID (16 bytes).
#   Bytes 20-23  Number of entries (4 bytes).
{
  # Preserve the original trust cache version and UUID.
  # Exclude the original entry count since we are adding another entry.
  head -c 20 "$FIRMWARE/restore.trustcache"

  # Write the updated entry count as a 4-byte little-endian integer.
  # The original trust cache contains 200 entries (0xC8).
  # Adding our Bash executable increases the count to 201 (0xC9).
  printf '\xc9\x00\x00\x00'

  # Each version 1 trust cache entry consists of 22 bytes.
  #   Bytes  0-19  CodeDirectory hash (20 bytes).
  #   Byte     20  Hash type (1 byte).
  #   Byte     21  Flags (1 byte).
  {
    # Skip the original 24-byte header by starting at the 25th byte.
    # Convert the existing binary entries to hexadecimal, placing each
    # entry on its own line of 44 hexadecimal characters (22 bytes * 2).
    tail -c +25 "$FIRMWARE/restore.trustcache" | basenc --base16 -w 44

    # Construct an additional trust cache entry for our Bash executable.
    # Append the SHA-256 hash type (02) and zero entry flags (00).
    printf '%s0200\n' "$CDHASH"

  # Sort all entries using byte-wise ordering, independent of the host locale.
  # Convert the sorted hexadecimal entries back to binary and append them
  # immediately after the newly constructed 24-byte header.
  } | LC_ALL=C sort | basenc --base16 -d

# Save the modified raw binary trust cache for use by QEMU.
} > $FIRMWARE/apple-bash.trustcache

echo "Successfully build a trustcache at $FIRMWARE"
