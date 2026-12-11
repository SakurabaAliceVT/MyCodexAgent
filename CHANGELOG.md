# 改訂履歴
## 2026-12-11
- 確定した共通規程、C/C++/Java規程、VTuber・わんコメ・ゲーム規程、Spring BootのJPA方針を初期登録。
- Java追加規程の未確定部分と今後の策定対象はDRAFT.mdで管理。
- Spring BootのJakarta Bean Validation（Hibernate Validator）の積極利用を確定。
- Java J12〜15を確定。Nginx等のTLS終端と保護された内部HTTPを許容し、TLS通信時の証明書・ホスト名検証は維持。
- Spring Boot SB1〜15を確定。OAuth/OIDC詳細は別途策定。
- SB16 OAuth/OIDC確定。独自Grant禁止、ハイブリッドAccess Token、WAFの有無確認と責務分担を追加。
- Minecraft MOD MC1〜14確定。標準ローダーは定めず対象Minecraft版と要件で選定。
- MODローダーML1〜5、JUnit・Mockito JT1〜12を確定。全言語共通の最終カバレッジ100%目標と未達理由の報告義務を追加。
- C/C++関連技術18規程を確定。CMake最低対応版4.0.0。その他は推奨案を採用。
- TypeScript・JavaScriptおよび関連技術の全25分野を確定。Node.jsはインストール済み最新LTS、ValidationはAjv第一選択・利用不能時Zod。
- SQL/DB規程確定。サービス適合性優先、MariaDB第一・PostgreSQL第二、明示指示なしのデータ移行禁止を全体規程に追加。
- Python・関連技術の全18分野（AI1/AI2基本含む）を確定。AI詳細は追加策定対象。
- AI3〜AI20詳細規程を確定。通常アルゴリズムで十分ならAI不使用、ただしユーザー明示指示時はAI採用。学習・推論・LLM・RAG・エージェント・評価・セキュリティ等を追加。
- C#/.NET・Unity関連規程を確定。AI開発はPythonのみに限定し、他言語はPython製AIサービスとの連携のみ許容する共通制限を追加。
- Rust・関連技術の全32分野を確定。AI開発はPythonのみ、RustはAIサービス連携のみ。
- Go・関連技術の規程を推奨案で確定。Go標準の公開名・package名・gofmtタブ/LFを例外とし、Toolchain無断取得禁止、AI開発Python限定、データ移行禁止を継承。
- HTML/CSS一般規程を確定。OBS・わんコメ固有追加案は検証分担以外保留。OBS実機検証はユーザー担当、Codexは通常ブラウザー検証まで。Luaを策定対象に追加。
- PowerShell関連全22分野確定。Verb-Noun関数・操作ファイル名、その他識別子原則UpperCamelCase、PS5.1文字コード例外、管理スクリプト作成権限と実行権限の分離を明記。
