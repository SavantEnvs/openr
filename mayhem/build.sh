#!/usr/bin/env bash
# Builds, in /mayhem: (1) openr's netlink library (openr/nl), its config library (openr/config) and the
# Thrift types they use, with the sanitizers + SanCov, linked into the fuzz harnesses and their -standalone reproducers; (2) the same
# library with normal flags and upstream's NetlinkTypesTest (the test.sh oracle). fmt/folly/fizz/wangle/mvfst/fbthrift/fb303
# come from the in-image prefixes built by mayhem/build-deps.sh, so no network is needed and the
# script is safe to re-run.
set -euo pipefail

[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=}"
[ -n "$MAYHEM_JOBS" ] || MAYHEM_JOBS=$(nproc)
: "${COVERAGE_FLAGS=}"
: "${STANDALONE_FUZZ_MAIN:=/opt/mayhem/StandaloneFuzzTargetMain.c}"
export CC CXX

SRC="${SRC:-/mayhem}"
cd "$SRC"
D=/opt/toolchains/deps
FBTHRIFT=$(echo $D/fbthrift-*); FB303=$(echo $D/fb303-*)
PREFIX="$(echo $D/fmt-* $D/folly-* $D/fizz-* $D/wangle-* $D/mvfst-* $FBTHRIFT $FB303 | tr ' ' ';')"
THRIFT1="$FBTHRIFT/bin/thrift1"

# Thrift codegen (what upstream's thrift_add_library does for these IDL files).
GEN="$SRC/mayhem/build-gen"
for f in configerator/structs/neteng/config/routing_policy.thrift openr/if/OpenrConfig.thrift \
         openr/if/Network.thrift openr/if/Types.thrift openr/if/KvStore.thrift; do
  dir=$(dirname "$f"); mkdir -p "$GEN/$dir"
  "$THRIFT1" --gen "mstch_cpp2:json,include_prefix=$dir" -I "$SRC" -I "$FBTHRIFT/include" -I "$FBTHRIFT/src" -I "$FB303/src" \
    -o "$GEN/$dir" "$f"
done

COMMON=(-G Ninja -DCMAKE_BUILD_TYPE= -DCMAKE_POSITION_INDEPENDENT_CODE=ON "-DCMAKE_PREFIX_PATH=$PREFIX"
        -DOPENR_ROOT="$SRC" -DGEN_DIR="$GEN")

# 1) Oracle: normal flags, upstream's NetlinkTypesTest.
cmake -S mayhem -B mayhem/build-tests "${COMMON[@]}" -DBUILD_FUZZ=OFF -DBUILD_ORACLE=ON \
  "-DCMAKE_C_FLAGS=-O1 $COVERAGE_FLAGS" "-DCMAKE_CXX_FLAGS=-O1 $COVERAGE_FLAGS"
cmake --build mayhem/build-tests -j"$MAYHEM_JOBS" --target netlink_types_test

# 2) Fuzz harnesses over the sanitized + SanCov-instrumented netlink library.
FLAGS="-O1 $SANITIZER_FLAGS -fsanitize=fuzzer-no-link $DEBUG_FLAGS"
cmake -S mayhem -B mayhem/build-fuzz "${COMMON[@]}" -DBUILD_FUZZ=ON -DBUILD_ORACLE=OFF \
  -DLSAN_OFF_SRC="$SRC/mayhem/lsan_off.cc" -DFUZZ_ENGINE="$LIB_FUZZING_ENGINE" \
  -DSTANDALONE_MAIN="$STANDALONE_FUZZ_MAIN" "-DCMAKE_C_FLAGS=$FLAGS" "-DCMAKE_CXX_FLAGS=$FLAGS"
TARGETS=(netlink_parse config_load)
ALL=()
for t in "${TARGETS[@]}"; do ALL+=("$t" "$t-standalone"); done
cmake --build mayhem/build-fuzz -j"$MAYHEM_JOBS" --target "${ALL[@]}"
for t in "${ALL[@]}"; do cp "mayhem/build-fuzz/$t" "/mayhem/$t"; done
