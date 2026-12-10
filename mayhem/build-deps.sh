#!/usr/bin/env bash
# Builds openr's C++ dependencies (fmt, folly, fizz, wangle, mvfst, fbthrift with its RPC stack, fb303)
# once, from the revisions openr pins in build/deps/github_hashes, into fixed $HOME-independent prefixes
# under /opt/toolchains/deps (SPEC §6.2 item 19). They stay uninstrumented (-O1 -g -gdwarf-3);
# mayhem/build.sh compiles openr's own code with the sanitizers and never needs the network.
set -euo pipefail
: "${MAYHEM_JOBS:=}"
[ -n "$MAYHEM_JOBS" ] || MAYHEM_JOBS=$(nproc)

FMT_VER=12.1.0
FMT_SHA=ea7de4299689e12b6dddd392f9896f08fb0777ac7168897a244a6d6085043fea
FOLLY_REV=5ce8bfbb4020f06e0136966560113e5e0e70a667     # build/deps/github_hashes/facebook/folly-rev.txt
FBTHRIFT_REV=dd433970dc57ffa84720267d05dc4ba5af7eac61  # build/deps/github_hashes/facebook/fbthrift-rev.txt
FIZZ_REV=db2ad32b4470d7da4dba7ae28b1a5fdec8e99cc6      # build/deps/github_hashes/facebookincubator/fizz-rev.txt
WANGLE_REV=3bcd0a22ae6de8f67ad9049e4ca4b116642a2f95    # build/deps/github_hashes/facebook/wangle-rev.txt
MVFST_REV=d1d0afeca2cd2cc60fa7cef94c30ae8e97b6a923     # build/deps/github_hashes/facebook/mvfst-rev.txt
FB303_REV=3bedebd9111aacdfd69f5cd5951979c55d1aab93     # build/deps/github_hashes/facebook/fb303-rev.txt

D=/opt/toolchains/deps
FMT=$D/fmt-$FMT_VER FOLLY=$D/folly-${FOLLY_REV:0:12} FBTHRIFT=$D/fbthrift-${FBTHRIFT_REV:0:12}
FIZZ=$D/fizz-${FIZZ_REV:0:12} WANGLE=$D/wangle-${WANGLE_REV:0:12} MVFST=$D/mvfst-${MVFST_REV:0:12}
FB303=$D/fb303-${FB303_REV:0:12}
FLAGS="-O1 -g -gdwarf-3"
W=/tmp/deps-build
rm -rf "$W"; mkdir -p "$W"
fetch_git() { # url rev dest
  mkdir -p "$3"; git -C "$3" init -q
  git -C "$3" fetch -q --depth 1 "$1" "$2"
  git -C "$3" checkout -q FETCH_HEAD
  rm -rf "$3/.git"
}
common() { # prefix
  echo -G Ninja -DCMAKE_BUILD_TYPE= -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DBUILD_SHARED_LIBS=OFF \
       "-DCMAKE_INSTALL_PREFIX=$1" "-DCMAKE_PREFIX_PATH=$FMT;$FOLLY;$FIZZ;$WANGLE;$MVFST;$FBTHRIFT;$FB303"
}

mkdir -p "$FMT/src"
curl -fsSL "https://github.com/fmtlib/fmt/archive/refs/tags/$FMT_VER.tar.gz" -o "$W/fmt.tgz"
echo "$FMT_SHA  $W/fmt.tgz" | sha256sum -c -
tar -xzf "$W/fmt.tgz" -C "$FMT/src" --strip-components=1
cmake -S "$FMT/src" -B "$W/fmt" $(common "$FMT") "-DCMAKE_CXX_FLAGS=$FLAGS" -DFMT_TEST=OFF -DFMT_DOC=OFF
cmake --build "$W/fmt" -j"$MAYHEM_JOBS" && cmake --install "$W/fmt"

fetch_git https://github.com/facebook/folly.git "$FOLLY_REV" "$FOLLY/src"
cmake -S "$FOLLY/src" -B "$W/folly" $(common "$FOLLY") "-DCMAKE_C_FLAGS=$FLAGS" "-DCMAKE_CXX_FLAGS=$FLAGS" \
  -DBUILD_TESTS=OFF -DBUILD_BENCHMARKS=OFF
cmake --build "$W/folly" -j"$MAYHEM_JOBS" && cmake --install "$W/folly"

build_git() { # name url rev prefix srcsub [cmake args...]
  local name=$1 url=$2 rev=$3 prefix=$4 sub=$5; shift 5
  fetch_git "$url" "$rev" "$prefix/src"
  cmake -S "$prefix/src/$sub" -B "$W/$name" $(common "$prefix") "-DCMAKE_C_FLAGS=$FLAGS" "-DCMAKE_CXX_FLAGS=$FLAGS" "$@"
  cmake --build "$W/$name" -j"$MAYHEM_JOBS" && cmake --install "$W/$name"
}
build_git fizz https://github.com/facebookincubator/fizz.git "$FIZZ_REV" "$FIZZ" fizz -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF
build_git wangle https://github.com/facebook/wangle.git "$WANGLE_REV" "$WANGLE" wangle -DBUILD_TESTS=OFF
build_git mvfst https://github.com/facebook/mvfst.git "$MVFST_REV" "$MVFST" . -DBUILD_TESTS=OFF
build_git fbthrift https://github.com/facebook/fbthrift.git "$FBTHRIFT_REV" "$FBTHRIFT" . \
  -DTHRIFT_RPC=ON -DTHRIFT_TESTS=OFF -DTHRIFT_BENCHMARKS=OFF -DTHRIFT_PY_DEPRECATED=OFF -DFETCHCONTENT_FULLY_DISCONNECTED=ON
build_git fb303 https://github.com/facebook/fb303.git "$FB303_REV" "$FB303" . -DPYTHON_EXTENSIONS=OFF

rm -rf "$W"
chmod -R a+rX "$D"
