#!/bin/bash
# Build universal, audio-only ffmpeg and ffprobe (LGPL) with libopenmpt and game-music-emu. Usage: decoders.sh <output dir>
set -euo pipefail
out=$(mkdir -p "$1" && cd "$1" && pwd); work=$(mktemp -d); prefix=$work/prefix; cd "$work"
export MACOSX_DEPLOYMENT_TARGET=11.0; jobs=$(sysctl -n hw.ncpu); both="-arch arm64 -arch x86_64 -O2"
curl -fsSL https://ffmpeg.org/releases/ffmpeg-7.1.1.tar.xz | tar xJ
curl -fsSL "https://lib.openmpt.org/files/libopenmpt/src/libopenmpt-0.7.13%2Brelease.autotools.tar.gz" | tar xz
curl -fsSL https://github.com/libgme/game-music-emu/archive/refs/tags/0.6.4.tar.gz | tar xz

(cd libopenmpt-*; ./configure --prefix="$prefix" --disable-shared --enable-static --disable-dependency-tracking --disable-openmpt123 --disable-examples --disable-tests \
  --without-zlib --without-mpg123 --without-ogg --without-vorbis --without-vorbisfile --without-portaudio --without-portaudiocpp --without-sndfile --without-flac \
  CFLAGS="$both" CXXFLAGS="$both" >/dev/null; make -j"$jobs" install >/dev/null)
cmake -S game-music-emu-0.6.4 -B gme -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DENABLE_UBSAN=OFF \
  -DCMAKE_OSX_ARCHITECTURES="arm64;x86_64" -DCMAKE_POLICY_VERSION_MINIMUM=3.5 >/dev/null
cmake --build gme -j"$jobs" --target install >/dev/null
cat "$prefix"/lib/pkgconfig/*.pc

audio=$(sed -n '/audio codecs/,/subtitles/p' ffmpeg-7.1.1/libavcodec/allcodecs.c | sed -n 's/.*ff_\([a-z0-9_]*\)_decoder.*/\1/p' | paste -sd, -)
for arch in arm64 x86_64; do
  mkdir "$arch"; (cd "$arch"
  PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" ../ffmpeg-7.1.1/configure --arch=$arch --enable-cross-compile --target-os=darwin --cc="clang -arch $arch" --cxx="clang++ -arch $arch" \
    --pkg-config=pkg-config --pkg-config-flags=--static --disable-x86asm --disable-autodetect --disable-doc --disable-debug --disable-network --disable-ffplay --disable-avdevice \
    --enable-zlib --enable-libopenmpt --enable-libgme --extra-libs="-lc++ -lz" \
    --disable-decoders --enable-decoder="$audio" --disable-encoders --enable-encoder=flac --disable-muxers --enable-muxer=flac \
    --disable-filters --enable-filter=aformat,anull,aresample,atrim >/dev/null || { tail -40 ffbuild/config.log; exit 1; }
  make -j"$jobs" ffmpeg ffprobe >/dev/null)
done
for t in ffmpeg ffprobe; do lipo -create "arm64/$t" "x86_64/$t" -output "$out/$t"; strip "$out/$t"; done
ls -la "$out"; otool -L "$out/ffmpeg"
{ echo "Mana Fountain runs these separate programs, built from unmodified sources by app/decoders.sh:"; echo "FFmpeg 7.1.1 (LGPL 2.1+) https://ffmpeg.org"; echo "libopenmpt 0.7.13 (BSD-3-Clause) https://lib.openmpt.org"; echo "game-music-emu 0.6.4 (LGPL 2.1+) https://github.com/libgme/game-music-emu"; echo
  cat ffmpeg-7.1.1/COPYING.LGPLv2.1 libopenmpt-*/LICENSE; } > "$out/LICENSES.txt"
