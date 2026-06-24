#!/usr/bin/env bash
# 最小構成 Etherpad のセットアップスクリプト
# 本家リポジトリと同じレイアウト(src=実体 / node_modules/ep_etherpad-lite -> ../src)を再現する。
set -euo pipefail
cd "$(dirname "$0")"

EP_VERSION="${EP_VERSION:-1.8.14}"

echo "[1/4] Etherpad コア(ep_etherpad-lite@${EP_VERSION})を取得..."
if [ ! -d src ]; then
  tmp="$(mktemp -d)"
  ( cd "$tmp" && npm pack "ep_etherpad-lite@${EP_VERSION}" >/dev/null )
  tar -xzf "$tmp"/ep_etherpad-lite-*.tgz -C "$tmp"
  mv "$tmp/package" src
  rm -rf "$tmp"
fi

echo "[2/4] 依存を src/node_modules に導入..."
( cd src && npm install --no-optional --legacy-peer-deps --no-audit --no-fund )

echo "[3/5] node_modules/ep_etherpad-lite シンボリックリンクを作成..."
mkdir -p node_modules var
ln -sfn ../src node_modules/ep_etherpad-lite

echo "[4/5] 起動時の更新チェックを無効化(egress ポリシーで 403 になり ERROR ログが出るため)..."
# 1.8.14 には DISABLE_UPDATE_CHECK 相当の設定が無いため、コア側の呼び出しを無効化する。
# src/ は .gitignore 対象 = 取得し直すたびに本パッチを当て直す(冪等)。
sed -i 's#^\( *\)UpdateCheck\.check();#\1// UpdateCheck.check(); // disabled: egress policy blocks static.etherpad.org#' src/node/server.js

echo "[5/5] 完了。'./start.sh' で起動できます (http://127.0.0.1:9001/)。"
