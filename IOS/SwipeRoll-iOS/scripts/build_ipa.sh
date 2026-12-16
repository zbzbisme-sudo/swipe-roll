#!/usr/bin/env bash
set -euo pipefail

echo "1/4 检查并生成 Xcode 工程..."
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "未检测到 xcodegen，正在使用 Homebrew 安装..."
  brew install xcodegen
fi

xcodegen generate

echo "2/4 编译真机 Release App (未签名模式，便于自签/AltStore/Sideloadly)..."
rm -rf build dist
xcodebuild \
  -project SwipeRoll.xcodeproj \
  -scheme SwipeRoll \
  -configuration Release \
  -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  clean build

echo "3/4 打包 Payload -> dist/SwipeRoll.ipa..."
mkdir -p dist/Payload
cp -R build/Build/Products/Release-iphoneos/SwipeRoll.app dist/Payload/
(cd dist && zip -qr SwipeRoll.ipa Payload)
rm -rf dist/Payload

echo "4/4 导出成功：$(pwd)/dist/SwipeRoll.ipa"
