#!/usr/bin/env bash
# ============================================================================
# Etherpad VPS セットアップ(root で実行)
#   - 専用ユーザー etherpad を作成(runtime を root で動かさない)
#   - 依存導入(install.sh / 未導入時のみ)
#   - systemd サービスとして常駐(127.0.0.1:9001・メモリ上限つき)
#
# nginx には一切触りません。公開(/etherpad)は deploy/nginx-etherpad.location.conf
# を既存 server{} に手動で貼る運用です(DEPLOY.md 参照)。
#   → これにより「Etherpad 側のミスで既存サイトを止める」リスクを構造的に排除。
# ============================================================================
set -euo pipefail

APP_DIR="${APP_DIR:-/var/common/etherpad}"
SVC_USER="${SVC_USER:-etherpad}"

[ "$(id -u)" -eq 0 ] || { echo "✗ root で実行してください: sudo $0"; exit 1; }
[ -d "$APP_DIR" ]   || { echo "✗ $APP_DIR がありません。先に git clone してください(DEPLOY.md 手順1)。"; exit 1; }
cd "$APP_DIR"
[ -f start.sh ] && [ -f settings.json ] || { echo "✗ $APP_DIR がリポジトリ直下ではないようです。"; exit 1; }

echo "[1/5] 専用ユーザー $SVC_USER を用意..."
if id -u "$SVC_USER" >/dev/null 2>&1; then
  echo "    既存ユーザーを使用"
else
  useradd --system --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$SVC_USER"
  echo "    作成: $SVC_USER (system, nologin)"
fi

echo "[2/5] Node を確認..."
NODE_BIN="$(command -v node || true)"
[ -n "$NODE_BIN" ] || { echo "✗ node が見つかりません。NodeSource 等でシステムに Node 18+ を導入してください。"; exit 1; }
echo "    node: $NODE_BIN ($("$NODE_BIN" -v))"

echo "[3/5] 依存導入(src/node_modules が無いときだけ install.sh)..."
if [ -d src/node_modules ]; then
  echo "    導入済みをスキップ"
else
  ./install.sh
fi

echo "[4/5] 所有権を $SVC_USER へ..."
chown -R "$SVC_USER:$SVC_USER" "$APP_DIR"

echo "[5/5] systemd サービスを導入..."
UNIT=/etc/systemd/system/etherpad.service
install -m 0644 deploy/etherpad.service "$UNIT"
# 環境に合わせて実値へ書き換え
sed -i \
  -e "s#^ExecStart=.*#ExecStart=$NODE_BIN --max-old-space-size=192 src/node/server.js#" \
  -e "s#^User=.*#User=$SVC_USER#" \
  -e "s#^Group=.*#Group=$SVC_USER#" \
  -e "s#^WorkingDirectory=.*#WorkingDirectory=$APP_DIR#" \
  -e "s#^ReadWritePaths=.*#ReadWritePaths=$APP_DIR#" \
  "$UNIT"
systemctl daemon-reload
systemctl enable --now etherpad.service

echo
echo "=== サービス状態 ==="
sleep 3
systemctl --no-pager --full status etherpad.service | head -n 12 || true

echo
echo "=== 待受確認(127.0.0.1:9001 のみ。0.0.0.0 が出たら settings.json を確認) ==="
ss -ltnp 2>/dev/null | grep ':9001' || echo "(ss 取得不可。ローカルからの疎通: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:9001/ || echo NG))"

echo
echo "=== メモリ ==="
systemctl show etherpad.service -p MemoryCurrent --value | awk '{printf "Etherpad MemoryCurrent: %.1f MB\n", $1/1024/1024}'
free -h | head -2

cat <<'NEXT'

------------------------------------------------------------------
✅ Etherpad は 127.0.0.1:9001 で常駐しました(外部未公開)。
次は nginx 連携(手動・慎重に)。DEPLOY.md の「4. nginx 連携」を参照:
  1) grep -rn etherpad /etc/nginx/   で重複が無いか確認
  2) deploy/nginx-etherpad.location.conf を既存 443 server{} の中に貼る
  3) sudo nginx -t   ← 成功を必ず確認(失敗したら reload しない)
  4) sudo systemctl reload nginx
  5) https://madgear.sytes.net/etherpad/ を開いて確認
------------------------------------------------------------------
NEXT
