#!/usr/bin/env bash

set -Eeuo pipefail

[[ $# -ne 3 ]] && { echo "Usage: $ ramdisk.sh <iPhone-ID>" \
                         "<iOS-version> <extracted-dir>" >&2; exit 1; }

# Use byte-wise sorting for hexadecimal entries regardless of the host locale.
# Mask group and other write permissions when creating files and directories.
export LC_ALL=C
umask 022

IPHONE_ID=$1
IOS_VERSION=$2
EXTRACTED=$3

# Keep local tools available after changing directories.
export PATH="$PATH:$HOME/.local/bin"
if [[ :$PATH: == *:.local/bin:* ]]; then
  # A relative .local/bin entry will point elsewhere after $ cd.
  PATH="$PWD/.local/bin:$PATH"
fi

# On iOS 11.1 this script skips both the hash lookup and trust cache creation.
if [[ $IOS_VERSION != 11.1 ]]; then
  # Match the first 40 hexadecimal digits of each CDHash in the ipsw output.
  # Take the first match and uppercase it to match basenc's Base16 output.
  CDHASH=$(ipsw --no-color macho info --sig "$EXTRACTED/bash" |
    grep -oE 'CDHash:[[:space:]]*[[:xdigit:]]{40}' |
    awk -F ':[[:space:]]*' 'NR == 1 {print toupper($2)}')
fi

# Ignore CDPATH so cd resolves a relative $EXTRACTED path from the current
# directory. From here on, restore.dmg and ./bash refer to files inside
# $EXTRACTED.
unset CDPATH
cd -- "$EXTRACTED"

# Stage each run in a private directory. The EXIT trap removes unfinished
# files on failure and the remaining temporary files after a successful run.
WORK=$(mktemp -d .ramdisk.XXXXXX)
trap 'rm -rf -- "$WORK"' EXIT

# Keep temporary files inside the extracted directory.
export TMPDIR="$PWD/$WORK"
export HOME="$TMPDIR" XDG_RUNTIME_DIR="$TMPDIR"
# Clear inherited overrides that could send tool data to unrelated paths.
unset LIBGUESTFS_TMPDIR XDG_CACHE_HOME XDG_CONFIG_HOME

# Keep the comma in the model ID out of QEMU's appliance kernel path.
# Cache the reusable libguestfs appliance one level above directories
# whose names include a model ID such as iPhone12,5.
export LIBGUESTFS_CACHEDIR="$(realpath ..)"

# IMAGE is a host path. DAEMONS and RESTORE_JOB identify the launchd
# configuration inside the guest filesystem.
IMAGE=$WORK/apple-bash.dmg
DAEMONS=/System/Library/LaunchDaemons
RESTORE_JOB=com.apple.restored_external.plist

# Copy the shared template and set the prompt to the iOS major version.
# For example, 13.0 becomes ios13-bash# followed by a space.
sed -E "s|<string>ios[0-9]+-bash# </string>|<string>ios${IOS_VERSION%%.*}-bash# </string>|" \
  ../console.plist > "$WORK/console.plist"

# iPhone X on iOS 11.1 boots without a trust cache.
if [[ $IOS_VERSION != 11.1 ]]; then
  # A version 1 trust cache starts with a 24-byte header.
  # Bytes 0-3 hold the version, 4-19 the UUID and 20-23 the entry count.
  # Skip 20 bytes and read the count as one unsigned little-endian integer.
  COUNT=$(od -An -tu4 --endian=little -j20 -N4 restore.trustcache)

  # Keep the version and UUID, increment the little-endian count and sort the
  # 22-byte entries.
  {
    # Copy the first 20 bytes, leaving the old count behind.
    head -c 20 restore.trustcache

    # This assumes Bash is a new entry. Format the incremented count as
    # eight hex digits, split it into byte pairs and reverse their order.
    # Decoding those pairs writes the 4-byte little-endian count.
    printf '%08X\n' "$((COUNT + 1))" | fold -w2 | tac | basenc --base16 -d

    # Sort the combined list as hex, then decode it back to binary.
    # One complete entry per line keeps each hash and its flags together.
    {
      # tail starts at byte 25 using 1 based numbering, past the header.
      # Each 22-byte entry becomes one line of 44 hexadecimal characters.
      tail -c +25 restore.trustcache | basenc --base16 -w 44

      # Append the 20-byte Bash CDHash, SHA-256 type 02 and flags 00.
      printf '%s0200\n' "$CDHASH"
    } | sort | basenc --base16 -d
  } > "$WORK/apple-bash.trustcache"
fi

# Work on a writable copy so the original restore image stays intact.
# Use copy-on-write cloning where available. For a regular copy, let cp
# leave long runs of zero bytes unallocated to save disk space.
copy_restore() {
  cp --reflink=auto --sparse=always restore.dmg "$IMAGE"
  chmod u+w "$IMAGE"
}

# iPhone X build 15B93 only. Update the block counts, bitmap and backup header.
grow_iphone_x() {
  # Extend the image file to 64 MiB. The following writes bring the HFS+
  # volume header and allocation bitmap in line with the new file size.
  truncate -s 64M "$IMAGE"

  # The two block counts start 44 bytes into the header at byte 1024.
  # Write both in big-endian order. Of 16,384 blocks of 4 KiB, 1,948 are free.
  # With bs=1, seek is a byte offset. conv=notrunc preserves the rest of the
  # image.
  printf '\x00\x00\x40\x00\x00\x00\x07\x9c' |
    dd of="$IMAGE" bs=1 seek=1068 conv=notrunc status=none

  # Each bitmap bit represents one allocation block. At byte 5900, 0xE0
  # keeps the first three blocks in this group allocated and frees the rest.
  # At byte 6143, 0x01 reserves the last block for the alternate header.
  printf '\xe0' | dd of="$IMAGE" bs=1 seek=5900 conv=notrunc status=none
  printf '\x01' | dd of="$IMAGE" bs=1 seek=6143 conv=notrunc status=none

  # Copy the updated 512-byte header from sector 2 to the second-to-last
  # sector of the enlarged image (131,072 sectors minus 2).
  dd if="$IMAGE" of="$IMAGE" bs=512 skip=2 seek=131070 count=1 conv=notrunc status=none
}

# Install Bash on either a copied HFS+ volume or a freshly formatted one.
# Keep the guestfish commands together so the appliance only starts once.
write_hfs() {
  # guestfish opens the image as a raw disk. The direct backend launches
  # its own appliance. Inside it, /dev/sda is the entire HFS+ volume.
  #
  # After mounting, the optional first argument supplies the tar import and
  # ownership commands for a rebuilt volume. On a copied volume it is empty.
  #
  # Move the restore job out of LaunchDaemons so launchd skips it at boot.
  # Install Bash as root with execute permission (0755) and the console job
  # as a root owned, readable plist (0644). Unmount after both uploads.
  LIBGUESTFS_BACKEND=direct guestfish --rw --format=raw -a "$IMAGE" <<EOF
run
mount-vfs rw hfsplus /dev/sda /
${1:-}

mv $DAEMONS/$RESTORE_JOB /System/Library/$RESTORE_JOB

upload ./bash /bin/bash
chmod 0755 /bin/bash
chown 0 0 /bin/bash

upload $WORK/console.plist $DAEMONS/org.qemu.$IOS_VERSION-bash.plist
chmod 0644 $DAEMONS/org.qemu.$IOS_VERSION-bash.plist
chown 0 0 $DAEMONS/org.qemu.$IOS_VERSION-bash.plist

umount-all
EOF
}

# Let 7-Zip create simple links. Preserve targets containing slashes verbatim.
repack_hfs() {
  local ROOT=$WORK/root FILE_PATH TARGET IMPORT

  # Read the APFS directory listing before extraction. The `awk`` program
  # builds `guestfish`` commands in IMPORT and records links in two files.
  # The first command imports the tar archive at the root of the new volume.
  # For links whose targets contain a slash, save the path in exclude and
  # the path/target pair in links so `ln`` can recreate the exact target.
  # For group 80, quote the path for guestfish and restore that group with
  # `lchown` after import, without following a symbolic link to its target.
  IMPORT=$(7z l -tapfs -ba -slt restore.dmg | awk -F ' = ' -v DIR="$WORK" '
    BEGIN { print "tar-in /dev/fd/3 /" }
    /^Path = / { FILE_PATH = substr($0, 8) }
    /^Symbolic Link = / && index($2, "/") {
      print FILE_PATH > (DIR "/exclude")
      print FILE_PATH "\t" $2 > (DIR "/links")
    }
    /^Group ID = 80$/ {
      QUOTED = FILE_PATH
      gsub(/["\\]/, "\\\\&", QUOTED)
      printf "lchown 0 80 \"/%s\"\n", QUOTED
    }
  ')

  # Extract the remaining files into the temporary host directory.
  # Read each saved pair at the tab and recreate the link at its original path.
  7z x -y -tapfs restore.dmg "-x@$WORK/exclude" "-o$ROOT" >/dev/null
  while IFS=$'\t' read -r FILE_PATH TARGET; do
    ln -sT -- "$TARGET" "$ROOT/$FILE_PATH"
  done < "$WORK/links"

  # Set the guest root and /dev permissions. The sticky bit on /private/var/tmp
  # limits who can remove or rename files in this shared writable directory.
  chmod 0755 "$ROOT"
  chmod 0555 "$ROOT/dev"
  chmod 1777 "$ROOT/private/var/tmp"

  # The model case supplies the image size. Format the empty image with
  # 4 KiB allocation blocks and a root directory owned by UID 0 and GID 0.
  truncate -s "$1" "$IMAGE"
  mkfs.hfsplus -b 4096 -U 0 -G 0 -M 755 -v AppleBash "$IMAGE" >&2

  # Keep stdin for the guestfish commands and send the tar stream over fd 3.
  # Give tar entries numeric owner and group 0. IMPORT restores group 80.
  # 3<&0 duplicates the pipe on descriptor 3 before the here document takes
  # over standard input. This avoids writing a temporary tar file to disk.
  tar --numeric-owner --owner=0 --group=0 -cf - -C "$ROOT" . | write_hfs "$IMPORT" 3<&0
}

# iOS 27. Append one aligned payload for a separate APFS import.
append_apfs_payload() {
  local SIZE SKIP

  # Stage two files under their intended guest paths. The console.plist takes
  # the restore job's name so the import replaces that job.
  install -Dm755 ./bash "$WORK/bin/bash"
  mkdir -p "$WORK$DAEMONS"
  mv "$WORK/console.plist" "$WORK$DAEMONS/$RESTORE_JOB"

  # Archive only the two staged files, using paths relative to the guest root.
  # With -b 32, tar pads the archive to a multiple of 32 * 512 bytes (16 KiB).
  tar --format=ustar --owner=0 --group=0 -b 32 -cf "$WORK/code" -C "$WORK" \
    bin/bash "${DAEMONS#/}/$RESTORE_JOB"

  # Use the archive's padded byte length as the block size for the importer.
  # GNU truncate rounds the image length up to the next multiple of SIZE,
  # leaving an already aligned image unchanged.
  SIZE=$(stat -c %s "$WORK/code")
  truncate -s "%$SIZE" "$IMAGE"

  # SKIP counts whole SIZE byte blocks before the archive. The first byte
  # of the appended archive is therefore at offset SKIP * SIZE.
  SKIP=$(( $(stat -c %s "$IMAGE") / SIZE ))

  # Append the archive after the APFS image and print its location.
  # A separate import step must still install the files into the volume.
  cat "$WORK/code" >> "$IMAGE"
  printf 'SIZE=%s SKIP=%s\n' "$SIZE" "$SKIP"
}

case "$IPHONE_ID,$IOS_VERSION" in
  # iPhone X on iOS 11.1 needs extra space before the HFS+ upload.
  iPhone10,3,11.1|\
  iPhone10,6,11.1)
    copy_restore
    grow_iphone_x
    write_hfs
    ;;

  # iOS 12.0 through 16.0 use the existing HFS+ filesystem as copied.
  iPhone11,2,12.0|\
  iPhone11,4,12.0|\
  iPhone11,6,12.0|\
  iPhone12,1,13.0|\
  iPhone12,3,13.0|\
  iPhone12,5,13.0|\
  iPhone13,1,14.1|\
  iPhone13,2,14.1|\
  iPhone13,3,14.1|\
  iPhone13,4,14.1|\
  iPhone14,2,15.0|\
  iPhone14,3,15.0|\
  iPhone14,4,15.0|\
  iPhone14,5,15.0|\
  iPhone14,7,16.0|\
  iPhone14,8,16.0|\
  iPhone15,2,16.0|\
  iPhone15,3,16.0)
    copy_restore
    write_hfs
    ;;

  # iOS 17.0.2, 18.0 and 26.0 use APFS source images. Rebuild their
  # contents on HFS+ using the image size chosen for each model family.
  # The iPhone 15 family uses a 320 MiB image.
  iPhone15,4,17.0.2|\
  iPhone15,5,17.0.2|\
  iPhone16,1,17.0.2|\
  iPhone16,2,17.0.2)
    repack_hfs 320M
    ;;

  # The iPhone 16 family uses a 384 MiB image.
  iPhone17,1,18.0|\
  iPhone17,2,18.0|\
  iPhone17,3,18.0|\
  iPhone17,4,18.0)
    repack_hfs 384M
    ;;

  # The iOS 26.0 models use a 784 MiB image.
  iPhone18,1,26.0|\
  iPhone18,2,26.0|\
  iPhone18,3,26.0|\
  iPhone18,4,26.0)
    repack_hfs 784M
    ;;

  # iOS 27.0 keeps the APFS image and appends the archive for later import.
  iPhone19,2,27.0|\
  iPhone19,3,27.0|\
  iPhone19,7,27.0)
    copy_restore
    append_apfs_payload
    ;;
esac

# Move the finished files out of WORK before the EXIT trap removes it.
# Replace earlier outputs in the extracted directory. The iOS 11.1 branch
# produces only the ramdisk and leaves any existing trust cache untouched.
mv -fT "$IMAGE" apple-bash.dmg
if [[ $IOS_VERSION != 11.1 ]]; then
  mv -fT "$WORK/apple-bash.trustcache" apple-bash.trustcache
fi

echo "Successfully build a RAM disk for $IPHONE_ID at $EXTRACTED"
