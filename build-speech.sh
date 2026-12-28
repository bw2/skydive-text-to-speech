#!/bin/bash
# Build the speech program and download its models: .build/SpeechWorker and .build/models.
# Later runs download nothing unless a file is missing or damaged.
set -euo pipefail
cd "$(dirname "$0")"

revision=2a6fab11d9a58509115c37b56a82a1b3357893b9
source="https://huggingface.co/FluidInference/kokoro-82m-coreml/resolve/$revision"
fetch() { curl -fsSL --retry 3 --proto '=https' --proto-redir '=https' --create-dirs -o "$2" "$source/$1"; }

mkdir -p .build/models .build/modules
while read -r hash path; do
    file=".build/models/$path"
    if echo "$hash  $file" | shasum -a 256 --check --status 2>/dev/null; then continue; fi
    echo "Downloading $path"
    case "$path" in
        */af_heart.bin) fetch ANE/af_heart.bin "$file" ;;
        */ANE/[ab][fm]_*.bin)
            voice=$(basename "$path" .bin)
            fetch "voices/$voice.json" ".build/voices/$voice.json"
            swift -module-cache-path .build/modules SpeechWorker/ConvertVoice.swift ".build/voices/$voice.json" "$file" ;;
        kokoro-82m-coreml/*) fetch "${path#kokoro-82m-coreml/}" "$file" ;;
        kokoro/*) fetch "${path#kokoro/}" "$file" ;;
    esac
    echo "$hash  $file" | shasum -a 256 --check --quiet
done < models.sha256

build=(swift build --package-path SpeechWorker --scratch-path .build/speech -c release --arch arm64)
"${build[@]}" --only-use-versions-from-resolved-file
cp "$("${build[@]}" --show-bin-path)/SpeechWorker" .build/
strip -x .build/SpeechWorker
codesign --force --sign - .build/SpeechWorker
