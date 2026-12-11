# Java 開発規程
## 言語・ビルド
Spring Boot使用時はSpring Boot規程のJava版、未使用時Java 21を基本。既存版維持、変更・プレビュー機能は理由付き事前承認。Eclipse Temurin推奨、原則x64、-Xlint:all、JVMオプションは要件に応じる。非推奨API原則禁止。
Maven優先、必要時Gradle（Minecraft MOD等の基盤を尊重）、各Wrapper、Gradle Kotlin DSL優先。Maven Central優先、依存・プラグイン版管理、SNAPSHOT原則禁止、BOM利用、必要時マルチモジュール、ローカルJAR直接依存原則回避、ビルド方式変更は承認。標準ソース・テスト配置。
## 型・構造
varは型が明確な場合、final積極利用、null不要ならプリミティブ優先、必要時ボックス型。Record/Sealed Class/Pattern Matching/switch式を適切に使用。ジェネリクス、Raw Type原則禁止、不要キャスト回避、Reflection必要時のみ、sun.*等内部API原則禁止。
.java、クラスとファイル名一致、共通命名・必要時逆ドメイン、最小公開範囲、メンバー原則private、コンポジション優先、Override必須、外部依存等はインターフェース。ワイルドカードimport原則禁止、static importは可読性を考慮、内部クラス必要時、JPMS要件次第、公開API等Javadoc。
## Lombok
コード簡素化のため積極的に使用可、アノテーション選定は自律判断、個別承認不要。Getter/Setter/Data/NoArgsConstructor/AllArgsConstructor/RequiredArgsConstructor/Builder/SuperBuilder/Value/Slf4j/EqualsAndHashCode/ToString/NonNull/Accessors/Cleanup/SneakyThrows等を適切に使用。手書きと同等の品質・安全性、カプセル化、アクセス制御、不変条件、必須項目検証、例外処理を維持。秘密・個人情報をtoStringに含めない、不要なGetter/Setter禁止。JPAでは遅延読み込み・循環参照・N+1・DB採番ID・可変フィールドとequals/hashCodeの整合性を確認。依存管理は共通規程に従う。
## null・例外
null最小化、Optionalは欠損可能な戻り値、フィールド/引数は原則回避、存在確認なしget禁止。必要時nullアノテーション。適切な例外、回復可能性等でchecked/uncheckedを選択、catch Exceptionは必要な境界、Throwable原則禁止、原因保持、try-with-resources、ライブラリのSystem.exit禁止、必要時独自例外。
## 標準ライブラリ
String、外部文字コードUTF-8、StringBuilder、java.time、java.nio.file、Collections Frameworkとインターフェース型宣言、Streamは可読性重視、並列Streamは安全性・効果確認、不変コレクション、金額BigDecimal、高精度整数BigInteger、UUID、標準HttpClient、SecureRandom。外部交換へのJava標準シリアライズ新規使用原則禁止。
## 並行処理
ExecutorService優先、I/O主体では仮想スレッド検討、CPU主体は適切なプール、CompletableFuture、標準同期・atomic・並行コレクション。volatileはJMMの保証に従い複合操作の原子性に注意。デーモンは終了時消失考慮、強制停止禁止、割込握り潰し禁止、Executor終了保証、ThreadLocalの生存期間・解放、スレッドセーフ範囲明確化。
## 外部ライブラリ候補
Spring Boot、標準HttpClient/OkHttp、Netty、Jakarta WebSocket、gRPC Java、Jackson、SnakeYAML、標準XML/Jakarta XML Binding、tomlj、Apache Commons CSV、protobuf-java、Hibernate ORM、JDBC/Spring Data JPA、jOOQ、HikariCP、Flyway、PostgreSQL JDBC/MySQL Connector/J/SQLite JDBC、Lettuce、RabbitMQ Java Client、SLF4J/Logback、picocli、JavaFX、標準暗号/Bouncy Castle、Nimbus JOSE + JWT、Apache Commons Compress/Commons/Guava、Caffeine、jsoup、Apache POI/PDFBox、ONNX Runtime Java、Micrometer、OpenTelemetry。Spring Boot使用時は管理依存・標準機能を優先し、JPA規程を遵守。
## 品質・配布・性能
JUnit Jupiter、Mockito、JUnit/AssertJ、Testcontainers、WireMock、JaCoCo、SpotBugs/PMD、Checkstyle、共通スタイル対応フォーマッター、必要時ArchUnit、JMH、Surefire/Failsafe、JFR/JDK Mission Control。
JAR、実行可能JAR優先、必要時WAR、jpackage/jlink、GraalVM Native Image検討、外部設定、必要時コンテナ。難読化は理由付き承認、ライブラリはMaven標準成果物。
GCデフォルト、計測に基づく調整、適切なヒープ、System.gc原則禁止、不要生成回避、必要性確認後プール、JNI必要時、FFMは版・対応確認、Unsafe原則禁止、JVM固有機能の移植性考慮、必要時プロファイリング。

## 追加実装規程（J12）
可能な限り不変オブジェクトを採用し、可変オブジェクトは必要に応じdefensive copyを行う。Date/Calendarよりjava.timeを優先。null比較にはObjects.isNull等、オブジェクト比較にはObjects.equals等を適宜使用。文字列の内容比較に==を使用しない。製品コードの標準出力は原則ロガーに置き換え、printStackTraceは原則禁止（CLIの意図した出力は除く）。コレクションは原則nullではなく空を返す。Lombok利用規程を維持する。
## クラス命名（J13）
責務に応じUserService、UserRepository、UserController、User、CreateUserRequest、UserResponse、SecurityConfig、UserNotFoundException、UserMapper、UserValidator、UserServiceTest、UserServiceIT、UserFactory、UserBuilder等の命名を推奨。インターフェースのI接頭辞は原則不要。実装は安易なImplより具体的な実装名を優先する（フレームワークが要求する命名は例外）。
## 起動・終了（J14）
mainは初期化・起動に限定し業務処理を分離。Graceful Shutdownを考慮し、必要に応じShutdown Hookを利用。CLI等の終了コードは成功0、異常非0。初期化失敗は原因記録・起動中止。起動時に必須設定を検証。バックグラウンド処理の生存期間・終了処理を明確化、外部接続を解放。強制終了を通常手段にしない。
## セキュリティ（J15）
信頼できない外部データのJavaネイティブデシリアライズは原則禁止。TLS通信時の証明書検証・ホスト名検証の無効化禁止。ただしNginx等の信頼できるリバースプロキシでTLS終端する場合は、保護された内部区間に限りHTTPを許容し、アプリ自身のTLS終端と当該区間のTLS固有検証を不要とする。外部への直接アクセスを防ぎ、プロキシとバックエンド間の信頼境界を明確化する。信頼できないネットワークを経由する場合はTLSと適切な検証を維持する。外向きHTTPS通信の検証は緩和しない。HTTP HostヘッダーとTLSホスト名検証は区別し、公開ホスト名と転送ヘッダーの信頼性をプロキシ境界で確保する。
XML解析はXXE対策必須。外部プロセスはProcessBuilder優先、外部入力を無検証でコマンド引数に使用しない。動的クラス読み込みは必要時のみ、Reflectionによるアクセス制限回避は原則禁止。機密情報のログ出力禁止、パスワードのメモリ保持期間を必要最小限にする。

## 詳細テスト規程
frameworks/junit.md、frameworks/mockito.mdおよびpolicies/testing.mdを適用。カバレッジの最終目標は100%。未達理由を報告する。Minecraft MODではframeworks/minecraftMod.mdと選択ローダーの個別規程も適用する。
