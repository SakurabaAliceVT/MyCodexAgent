# Go言語規程
## 実行環境・命名
公式Go Toolchain、インストール済みサポート対象最新安定版、既存指定維持、必要版がない場合は報告し導入/更新承認。x64基本。Go Modules。AI開発はPythonのみ、GoはPython製AIサービスのクライアント連携のみ。
公開識別子UpperCamelCase、非公開lowerCamelCase（型も公開範囲に従う）、定数も同様、略語・標準API/生成コード・外部契約はGo慣例優先。package名は短い小文字単語、不要なunderscore/MixedCaps回避、ファイル名共通規程を基本に_test.go・OS/arch suffix等Go規則優先。gofmt標準タブ・括弧配置・LFをGoソースの例外とし、他文書は共通規程。既存ユーザー作成ファイルは無断全面整形禁止、必要な整形の競合は報告。行長120目安、無理な折返し禁止、日本語コメント/doc、公開docは識別子で開始。標準/外部/内部import、不要alias/dot import回避。
## 型・設計
静的型・型推論、struct、利用側の小さいinterface、composition、Embedding必要時、New等factory、DI明示、generics有用時、any/reflection必要時限定、型assertion安全確認、pointer/value receiverの状態変更・copy・method set整合、zero value有用性、slice/mapのnil・共有・容量、map並行安全、公開最小、global可変原則禁止、init副作用最小、内部package活用、不要抽象化禁止。
## エラー・資源
error明示処理、無視禁止、fmt.Errorf %w、errors.Is/As、必要時独自型、panic回復不能等のみ、recover障害境界、log.Fatal/os.Exitアプリ境界のみ、defer適切・loop寿命注意、Close/Flushのerror処理、context伝播、外部入力検証。unsafe原則禁止、必要性・安全性契約文書化、CGO標準困難時限定、独立review重点。
## 標準ライブラリ・候補
net/http、encoding/json、context、errors、fmt、io、os、path/filepath、time、sync、sync/atomic、crypto/rand、crypto/tls、crypto/sha256、log/slog、flag、database/sql、net、testing、httptest、os/exec（安全な引数）。金額は固定小数/整数等、float安易使用禁止。外部候補Gin/Chi/Echo/Fiber、GORM/Ent/sqlc、go-sql-driver/mysql/pgx/modernc.org/sqlite/mattn/go-sqlite3、golang-migrate/Goose、go-playground/validator、coder/websocket/Gorilla WebSocket、grpc-go/公式Protobuf、Cobra、go-redis、amqp091-go、OpenTelemetry、Testify/GoMock。標準優先、依存保守/license/脆弱性・互換性確認。JSON外部field lowerCamelCase明示、外部仕様優先。該当frameworks併読。
