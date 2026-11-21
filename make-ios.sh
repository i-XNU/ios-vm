#!/usr/bin/env bash

# iPhone's IPSW files do not ship/contain any shell utilities.

# We target an iOS 11.1 env by pinning its SDK and compiling code for it.

set -Eeuo pipefail

export IOS_SDK="$(realpath -e "sdk/iPhoneOS11.2.sdk")"

IOS=11.1

BASH_BUILD=build/bash-build
SRC="$(realpath -e "bash")"

mkdir -p $BASH_BUILD firmware

FIRMWARE="$(realpath -e "firmware")"

cmp -s src/ostype.h $BASH_BUILD/ostype.h || cp -- src/ostype.h $BASH_BUILD/

cd $BASH_BUILD

CC="clang --target=arm64-apple-ios$IOS -isysroot ${IOS_SDK:?SDK path is missing}" \
AR=llvm-ar                                                                        \
RANLIB=llvm-ranlib                                                                \
YACC='bison -y'                                                                   \
CFLAGS='-Os -fcommon -std=gnu89'                                                  \
LDFLAGS='-fuse-ld=lld -Wl,-dead_strip'                                            \
"$SRC/bash-3.2/configure"                                                         \
  --build=x86_64-pc-linux-gnu                                                     \
  --host=aarch64-apple-darwin17                                                   \
  --prefix=/usr                                                                   \
  --disable-nls                                                                   \
  --without-bash-malloc                                                           \
  --disable-readline                                                              \
  --disable-job-control                                                           \
  --disable-net-redirections

make y.tab.c

make -j$(nproc)                                                               \
  CC="clang --target=arm64-apple-ios11.1 -isysroot \"$IOS_SDK\" -fuse-ld=lld" \
  CC_FOR_BUILD=clang                                                          \
  CFLAGS_FOR_BUILD='-O2 -std=gnu89 -DCROSS_COMPILING'                         \
  LDFLAGS_FOR_BUILD=                                                          \
  bash

echo "Done building Apple's OSS Bash."

file bash
realpath bash

cmp -s bash $FIRMWARE/bash || cp -- bash $FIRMWARE

# https://github.com/apple-oss-distributions/shell_cmds
# https://github.com/apple-oss-distributions/file_cmds
# https://github.com/apple-oss-distributions/system_cmds

cd ../
