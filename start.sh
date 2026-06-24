#!/usr/bin/env bash
# 最小構成 Etherpad 起動スクリプト
# - 本番モード(NODE_ENV=production): 開発モードより軽量・高速・安全
# - --max-old-space-size=192: Node の V8 ヒープ上限を 192MB に制限(暴走防止)
set -e
cd "$(dirname "$0")"

export NODE_ENV=production
# 更新チェックは install.sh 側でコア呼び出しを無効化済み(1.8.14 には無効化用の環境変数が無い)。

exec node --max-old-space-size=192 src/node/server.js "$@"
