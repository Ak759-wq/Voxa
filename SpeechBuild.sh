#!/bin/bash
set -euo pipefail
out="$PWD/.speech"
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if [[ ! -x "$out/whisper-cli" ]]; then
  git clone -q --depth 1 --branch v1.8.2 https://github.com/ggml-org/whisper.cpp "$work/src"
  test "$(git -C "$work/src" rev-parse HEAD)" = 4979e04f5dcaccb36057e059bbaed8a2f5288315
  cmake -S "$work/src" -B "$work/build" -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DWHISPER_BUILD_TESTS=OFF
  cmake --build "$work/build" --target whisper-cli -j 3
  cp "$work/build/bin/whisper-cli" "$out/"
  cp "$work/src/LICENSE" "$out/whisper.cpp-LICENSE"
  curl -fsSL https://raw.githubusercontent.com/openai/whisper/main/LICENSE -o "$out/Whisper-LICENSE"
fi
if [[ ! -f "$out/ggml-tiny.en.bin" ]]; then
  curl -fL --retry 3 https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-tiny.en.bin -o "$out/ggml-tiny.en.bin"
fi
echo "c78c86eb1a8faa21b369bcd33207cc90d64ae9df  $out/ggml-tiny.en.bin" | shasum -c -
say -o "$work/test.aiff" "Open Calculator"
afconvert -f WAVE -d LEI16@16000 -c 1 "$work/test.aiff" "$work/test.wav"
"$out/whisper-cli" -m "$out/ggml-tiny.en.bin" -f "$work/test.wav" -nt -np | tee "$work/result"
grep -iq calculator "$work/result"
