# Node.js（ND1）
インストール済み最新LTS（既存指定版維持）、無断導入更新禁止。node: import、fs/promises優先、同期I/O起動時等以外回避、path、Buffer/TypedArray、Stream/pipeline、CPU負荷worker_threads、spawn/execFile優先、外部入力入りshell原則禁止。環境変数/外部設定と起動時検証（Ajv優先、利用不能時Zod）、イベントループ長時間ブロック禁止、未処理例外記録・適切な終了復旧、SIGTERM/SIGINT等、サーバーGraceful Shutdown必須、運用基盤監視、systemd/WinSW優先、native addon必要時のみNode-API優先・x64基本。
