# etherpad-minimal

最小構成の [Etherpad](https://etherpad.org/) です。Docker を使わず **Node.js で直接実行**し、
DB は純 JavaScript の **dirtyDB**(ネイティブ依存なし)を使うことで、追加ビルドなしで動きます。

- メモリ: 約 150〜165MB(本番モード + V8 ヒープ上限 192MB)
- DB: `var/dirty.db`(全データをメモリ保持。デモ・少人数向け)
- 待受: `127.0.0.1:9001`(外部公開はせず、nginx リバースプロキシ経由を想定)

## セットアップ(ローカル / 単体起動)

```bash
./install.sh      # 依存導入 + ディレクトリ構成を自動セットアップ
./start.sh        # 起動(http://127.0.0.1:9001/)
```

## VPS に既存サイト相乗りでデプロイする場合

既存の nginx + ドメインに **サブパス `/etherpad`** で相乗りさせる手順・設定一式は
[`deploy/`](deploy/) にあります。

- [`deploy/DEPLOY.md`](deploy/DEPLOY.md) — 手順書(専用ユーザー + systemd + nginx 連携 + ロールバック)
- [`deploy/setup.sh`](deploy/setup.sh) — 専用ユーザー作成・依存導入・systemd 常駐(nginx には触れない)
- [`deploy/etherpad.service`](deploy/etherpad.service) — systemd ユニット(メモリ上限つき)
- [`deploy/nginx-etherpad.location.conf`](deploy/nginx-etherpad.location.conf) — 既存 `server{}` に貼る location 雛形

`/etherpad` サブパス配下での動作(静的アセット・WebSocket・REST API)は nginx で検証済み。
Etherpad 側の追加設定は不要(base URL と socket.io path はブラウザ URL から導出される)。

`install.sh` は以下を行います。

1. `src/`(Etherpad コア = `ep_etherpad-lite`)を npm から取得
2. 依存を `src/node_modules` に導入(`--no-optional --legacy-peer-deps`)
3. `node_modules/ep_etherpad-lite -> ../src` のシンボリックリンク作成
   （本家 Etherpad と同じレイアウト。相対 require と `ep_etherpad-lite` 名前解決を同一実体に揃えるため）
4. 起動時の更新チェック(`UpdateCheck.check()`)を無効化
   （1.8.14 には無効化用の設定が無く、egress ポリシーで `static.etherpad.org` への接続が 403 になり
   起動毎に ERROR ログが出るため。`src/` 再取得のたびに当て直す冪等パッチ）

## 構成のポイント

- **Docker 不使用**: Node 直実行のほうがコンテナ層が無いぶん軽量。
- **dirtyDB 採用**: SQLite(`better-sqlite3`)はビルド時にバイナリ取得が必要なため、
  ネイティブ依存ゼロの dirtyDB を採用。長期・大量利用なら MySQL/PostgreSQL 等に差し替え推奨。
- **本番モード**: `start.sh` 内で `NODE_ENV=production` を設定。

## 管理

```bash
# 起動(バックグラウンド)
nohup ./start.sh > var/etherpad.log 2>&1 &
# 停止
pkill -f "src/node/server.js"
# ログ
tail -f var/etherpad.log
```

## 注意

- `node_modules` と `var/`(DB・ログ・鍵)は Git 管理対象外（`.gitignore`）。
- API キーは初回起動時に `APIKEY.txt` として自動生成されます（コミットしないこと）。
