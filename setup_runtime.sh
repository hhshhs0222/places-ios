#!/usr/bin/env bash
# 将「紫水晶 Amethyst-iOS-Runtime」运行时包嵌入 places iOS 工程。
# 用法: ./setup_runtime.sh /path/to/amethyst.zip
# 说明: 本脚本把运行时解压到 Resources/Runtime/，供 App 打包时嵌入。
#       真正的 Frameworks 嵌入与重签名需由豆包在 Xcode 构建阶段完成（见 README）。
set -euo pipefail

ZIP="${1:-}"
if [[ -z "$ZIP" || ! -f "$ZIP" ]]; then
  echo "用法: $0 <amethyst运行时.zip>" >&2
  exit 1
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HERE/Resources/Runtime"
rm -rf "$DEST"
mkdir -p "$DEST"

TMP="$(mktemp -d)"
unzip -q "$ZIP" -d "$TMP"

# 找到 Amethyst-iOS-Runtime 根目录
ROOT="$(find "$TMP" -maxdepth 2 -type d -name 'Amethyst-iOS-Runtime' | head -1)"
if [[ -z "$ROOT" ]]; then
  echo "压缩包内未找到 Amethyst-iOS-Runtime 目录" >&2
  exit 1
fi

for sub in Frameworks java_runtimes libs libs_caciocavallo libs_caciocavallo17; do
  if [[ -d "$ROOT/$sub" ]]; then
    cp -R "$ROOT/$sub" "$DEST/"
    echo "已嵌入: $sub"
  fi
done
cp "$ROOT/README.md" "$DEST/RUNTIME_README.md" 2>/dev/null || true
cp "$ROOT/SHA256SUMS.txt" "$DEST/" 2>/dev/null || true

rm -rf "$TMP"
echo "运行时已就绪: $DEST"
echo "下一步: xcodegen generate && 用 Xcode 打开 places.xcodeproj（详见 README）"