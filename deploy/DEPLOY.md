# Etherpad デプロイ手順(madgear.sytes.net / 既存ポータル相乗り)

既存の本番ポータル(Laravel + nginx + Let's Encrypt)が動く VPS に、Etherpad を
**サブパス `https://madgear.sytes.net/etherpad`** で相乗りさせる手順。

```
ブラウザ ──https://madgear.sytes.net/etherpad/──▶ [既存nginx:443] ──proxy──▶ 127.0.0.1:9001 (Etherpad)
```

## 大原則(既存サイトを止めない)

- Etherpad は **127.0.0.1:9001** のみで待受。外部ポートは開けない。
- nginx は **既存 server{}(443)に location を足すだけ**。新しい server ブロックを作らない。
- **証明書は新規取得しない**(既存の madgear.sytes.net 証明書に相乗り)。certbot は触らない。
- nginx を変えたら **必ず `nginx -t` 成功 → reload**。失敗を残さない(2026-06-23 全停止の教訓)。
- Etherpad は専用ユーザー + systemd + **メモリ上限**で隔離(OOM の巻き添え防止)。

## 前提

- Node.js 18+ がシステムに入っていること(`command -v node` で確認)。
  無ければ NodeSource 等で導入: 例)`curl -fsSL https://deb.nodesource.com/setup_18.x | sudo -E bash - && sudo apt-get install -y nodejs`
- git が使えること。

---

## 1. 配置(コードを置く)

```bash
sudo mkdir -p /var/common
sudo git clone https://github.com/cho868/etherpad-minimal.git /var/common/etherpad
cd /var/common/etherpad
# 作業ブランチを使う場合(main 未マージなら):
sudo git checkout claude/wizardly-bohr-sh8eok
```

## 2. セットアップ(専用ユーザー + 依存 + systemd 常駐)

```bash
sudo ./deploy/setup.sh
```

`setup.sh` が行うこと(nginx には触れない):

1. 専用ユーザー `etherpad`(system / nologin)を作成
2. `install.sh` で Etherpad コア + 依存を導入(`src/node_modules`)
3. 所有権を `etherpad` に変更
4. `deploy/etherpad.service` を `/etc/systemd/system/` に設置し、node パス等を実値に調整
5. `systemctl enable --now etherpad.service` で常駐開始

## 3. ローカル疎通とメモリ確認(nginx 前に必ず)

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:9001/   # → 200
ss -ltnp | grep 9001                                              # → 127.0.0.1:9001 のみ(0.0.0.0 はNG)
systemctl status etherpad --no-pager

# メモリ(2GB・既存サイト同居。available の残りを確認)
free -h
ps aux --sort=-%mem | head
systemctl show etherpad -p MemoryCurrent --value   # 実測(目安 ~160MB、上限 320M)
```

`MemoryMax=320M` を超えると Etherpad だけが OOM kill され自動再起動します(既存サイトは無傷)。

---

## 4. nginx 連携(ここが最重要・手動・慎重に)

### 4-1. 既存設定との重複チェック
```bash
grep -rn "etherpad\|location /etherpad" /etc/nginx/
grep -rn "server_tokens" /etc/nginx/        # 二重定義は emerg で全停止の原因
```

### 4-2. location を既存 server{} の中に貼る
`deploy/nginx-etherpad.location.conf` の中身を、
`/etc/nginx/sites-available/portal` の **443 の `server { ... }` の内側**に貼り付ける。
(新しい `server {}` を作らない。`server_name madgear.sytes.net` の重複は競合)

include で読ませてもよい(編集ミスが少なくおすすめ):
```nginx
# 443 の server { } の中に1行
include /var/common/etherpad/deploy/nginx-etherpad.location.conf;
```

### 4-3. 構文テスト → reload(順序厳守)
```bash
sudo nginx -t          # ★ "test is successful" を必ず確認
# 失敗したら絶対に reload しない。貼った行を消して再度 nginx -t が通る状態に戻す。
sudo systemctl reload nginx
```

## 5. 公開確認

```bash
curl -s -o /dev/null -w "%{http_code}\n" https://madgear.sytes.net/etherpad/   # → 200
curl -s -o /dev/null -w "%{redirect_url}\n" https://madgear.sytes.net/etherpad  # → .../etherpad/ (308)
```
ブラウザで `https://madgear.sytes.net/etherpad/` を開く →
2つのブラウザ/タブで同じパッドを開き、リアルタイム同期(WebSocket)を確認。

> サブパス動作はサンドボックスの nginx で検証済み:
> 静的アセット・`locales.json`・socket.io ハンドシェイク(200)・WebSocket upgrade(101)・
> REST API すべて `/etherpad/` 配下で 200。Etherpad 側の追加設定は不要
> (base URL と socket.io path はブラウザ URL から導出され、nginx のプレフィックス除去と整合)。

---

## ロールバック(Etherpad だけ撤去・既存サイトは無傷)

```bash
# 1) nginx の location を外す(貼った行/インクルードを削除)→ 必ずテスト
sudo nginx -t && sudo systemctl reload nginx
# 2) サービス停止・無効化
sudo systemctl disable --now etherpad.service
sudo rm -f /etc/systemd/system/etherpad.service && sudo systemctl daemon-reload
# 3)(任意)コード削除
sudo rm -rf /var/common/etherpad
```

## 運用メモ

- ログ: `journalctl -u etherpad -f`
- 再起動: `sudo systemctl restart etherpad`
- DB は dirtyDB(`var/dirty.db`・全データをメモリ保持)。少人数/デモ向け。
  リビジョン蓄積でメモリは緩やかに増えるため、長期・大量利用になったら
  SQLite(better-sqlite3, 要ネイティブビルド)や MySQL/PostgreSQL へ移行推奨。
- API キーは初回起動時に `/var/common/etherpad/APIKEY.txt` に自動生成(コミット禁止)。
- 完成したら公開URL `https://madgear.sytes.net/etherpad/` をポータルのリンク集へ。
