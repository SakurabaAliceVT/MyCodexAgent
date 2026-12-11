# Spring Boot 開発規程
リレーショナルDBへの操作は原則Spring Data JPA、Hibernate ORM、jakarta.persistence、JpaRepository。modelにエンティティ、repositoryに永続化、serviceに業務処理・原則Transactional境界、controllerに入出力。単純検索はDerived Query Methods、複雑検索はJPQL/Criteria API/Specification。ネイティブSQLはJPAで困難な場合のみ。N+1・不要取得・遅延読み込みに注意。APIは原則DTOに変換。スキーマ変更Flyway、本番Hibernate自動作成・変更禁止。
JDBC/JdbcTemplate/MyBatis/jOOQ等による代替は必要性・JPAで困難な理由を添えた事前承認。非リレーショナルDBは対象外。DB製品・版は個別要件。

## 入力値検証（Validation）
spring-boot-starter-validationを積極的に導入し、Jakarta Bean Validation（Hibernate Validator）を優先する。依存バージョンはSpring Bootの管理に従う。標準制約（NotNull、NotBlank、NotEmpty、Size、Min、Max、Positive、Email、Pattern等）で表現可能な検証を手動で重複実装しない。Request DTO、ネストしたオブジェクト、コレクション要素、リクエストパラメーター、必要なServiceメソッド・ConfigurationPropertiesに適切な制約を付与する。Validによるカスケード検証、Validatedによる検証グループ・メソッド検証は対象Springのバージョンと適用方式を確認して利用する。標準で表現困難な再利用可能な制約はConstraintValidator等で実装する。DB参照を伴う業務制約はService・DB制約で保証し、認証・認可をValidationで代替しない。検証エラーは統一形式で返し、機密入力値や内部情報を公開しない。正常・異常・境界値をテストする。公式資料: https://docs.spring.io/spring-boot/reference/io/validation.html および https://docs.spring.io/spring-framework/reference/web/webmvc/mvc-controller/ann-validation.html 。対象版の公式文書を参照する。

## リバースプロキシ・TLS終端
Nginx等でTLS終端し、保護された内部区間でSpring BootへHTTP転送する構成を許容する。バックエンドはループバック・専用ネットワーク等に限定し、外部から直接アクセスさせない。公開ホスト名の許可・不正Host拒否、Forwarded/X-Forwarded-*の信頼境界を設計し、クライアント由来の偽装ヘッダーを除去または上書きする。信頼するプロキシからの転送情報のみ利用し、外部HTTPSのURL生成・リダイレクト・Secure Cookie等を正しく扱う。内部区間が信頼できない場合はTLSを維持する。外向きHTTPSの証明書・ホスト名検証は無効化しない。Java規程J15も参照する。

## SB1 バージョン・開発環境
新規開発時点の最新安定Spring Boot、正式対応する最新Java LTSを基本とし、対象版の公式対応表と依存関係の互換性を確認する。Maven優先、Boot BOM・公式Starter優先、既存版変更は事前承認、SNAPSHOT/RC原則禁止。Spring MVC・組み込みTomcat標準、リアクティブ要件時WebFlux。
## SB2 DI・Bean
コンストラクターインジェクション、Lombok RequiredArgsConstructor積極利用、フィールド注入原則禁止、Setter注入必要時のみ、Autowired省略可能なら省略。Configuration/Beanを適切に使用。Singleton基本、リクエスト固有可変状態を保持しない。循環依存原則禁止、回避目的のLazy原則禁止、ApplicationContext直接取得は必要時のみ。
## SB3 MVC
model/repository/service/controllerを基本とし、RestController（REST）、Controller（HTML）、Service、Spring Data JPAを利用。EntityとDTO分離、手動またはMapStructで変換。Serviceインターフェースは必要時のみ。Controller間呼出原則禁止、Repositoryは原則Service経由。共通処理は適切なコンポーネントへ分離。dto/config/security/exception/mapper/validation/component等は必要時のみ作成。
## SB4 JPA・Hibernate
既確定のJPA規程に加え、IDはLong/UUID等を要件で選択、採番はDB・用途に応じる。テーブル・カラム名明示。関連取得は原則LAZY、Cascadeは必要操作のみ、ALLはライフサイクル一致時のみ、orphanRemovalは削除要件次第。Open Session in Viewは無効。EntityGraph/Fetch Join等でN+1対策、Pageable/Page/Slice、必要時バッチ処理、楽観ロックVersion、悲観ロック必要時、JPA Auditing積極利用。EntityへのLombokは安全性確認。本番DDLはvalidate/none、Flywayで変更。
## SB5 トランザクション
Service境界・Transactional優先、読取専用readOnly、REQUIRED、DB既定分離レベルを基本。例外別rollback、必要なtimeout、長時間トランザクション内外部API原則回避、自己呼出によるAOP適用漏れ防止。必要時Outbox/Saga、TransactionTemplate。
## SB6 Spring Security
認証・認可が必要なら原則Spring Security必須。SecurityFilterChain、Deny by Default、認証方式は要件で決定。Role/Authority、PreAuthorize等積極利用。Argon2/BCrypt等、JWTはOAuth2 Resource Server等優先。CSRFは認証方式・トークン送信方法で設定、CORSは必要範囲のみ、セッションは方式に応じる。セッション固定対策有効、Security Headers原則有効、認証失敗で内部情報非公開、認証認可テスト必須。Nginx TLS終端許容。独自認証は標準で困難な場合のみ。OAuth詳細はSB16およびpolicies/oauth.mdを参照。
## SB7 設定
application.yml、Profiles（dev/test/prod）、ConfigurationProperties優先、Valueは単純設定等のみ、Bean Validationで設定検証。秘密は環境変数・外部Secret管理。本番に開発設定を混入させない、可能な限り再ビルド不要、Profileは起動引数・環境変数等から指定。
## SB8 REST・Validation
JSON/Jackson、既確定Validation規程に従う。適切なHTTPステータス、必要時ResponseEntity、springdoc-openapi等優先、開発Swagger UI積極利用、本番は原則非公開または認証必須。必要時API版管理、JSON lowerCamelCase、日時ISO 8601、アップロード容量・形式・内容検証。
## SB9 例外
RestControllerAdvice/ExceptionHandler、ProblemDetail優先、必要時独自業務例外、機械判定可能コード、項目別Validationエラー。スタックトレース非公開、予期しない例外500、必要時追跡ID、不要な重複ログ回避。
## SB10 非同期・定期実行・イベント
Async、Spring管理TaskExecutor、I/O主体の仮想スレッド検討、Scheduled、Cron外部化、業務タイムゾーン明示、必要時排他・複数インスタンスでShedLock等。ApplicationEventPublisher、TransactionalEventListener、永続化必要ならMQ等。非同期例外捕捉・記録・必要時再試行、起動処理ApplicationRunner等。
## SB11 キャッシュ・通信
Spring Cache、ローカルCaffeine、分散Redis、適切なTTL・更新削除時無効化。同期RestClient、リアクティブWebClient、新規RestTemplate原則回避、接続応答等timeout明示。必要時Resilience4j等、Spring AMQP等、Spring WebSocket優先。
## SB12 ログ・監視
SLF4J/Logback、Lombok Slf4j積極利用、Actuator、Micrometer、必要時OpenTelemetry。Actuator公開最小限、必要時別ポート・認証、本番構造化ログ推奨、必要時MDC、機密ログ禁止、必要時Readiness/Liveness個別管理。
## SB13 Flyway
src/main/resources/db/migration、SQL優先、標準命名、適用済み原則変更禁止、新規マイグレーションで修正、本番clean禁止、repair事前承認、必要な初期データ管理、テストデータ分離、失敗時原則起動中止、本番適用事前承認・バックアップ・復旧計画。
## SB14 テスト
JUnit Jupiter/Mockito、SpringBootTest、WebMvcTest/MockMvc、DataJpaTest、必要時JsonTest、Testcontainers優先・原則本番同DB製品、H2代替は製品固有動作非依存時のみ、Spring Security Test、WireMock等、対象版推奨のBeanモック、不必要な全Context起動回避、テストProfile分離、Flyway含む検証、テスト間データ独立、API正常異常境界権限検証。
## SB15 配布・運用
実行可能JAR、WAR必要時のみ、コンテナ要件次第、Linux systemd/Windows WinSW優先、Nginx推奨、TLS終端既確定規程、Graceful Shutdown基本、ポート外部化、プロキシ配下内部待受、専用最小権限アカウント、DevTools開発限定、必要時AOT/Native Image、本番デプロイ事前承認、運用基盤で適切な障害再起動。

## SB16 OAuth/OIDC
policies/oauth.mdを適用。Spring Security OAuth2 Client/Login、Resource Server、対象版のSpring公式Authorization Serverを優先。自社Access Tokenはハイブリッド型。JWT検証後に専用識別子を解決し、現在の権限・状態とscopeを検証する。標準のJwtDecoder等を利用し、独自署名検証を行わない。必要な認証変換・ユーザー照会を分離し、認可サーバーの永続化実装は対象版公式仕様とJPA規程に従い、例外が必要なら承認を得る。Spring Security Testを優先し、共通OAuthテストに加えて実際の署名検証・照会・失効の結合テストを行う。WAFはpolicies/security.mdに従い要件定義時に有無・責務を確認する。

Flywayはframeworks/flyway.mdおよびpolicies/database.mdを併読。明示指示なしのデータ移行処理・スクリプト作成・実行は禁止。
