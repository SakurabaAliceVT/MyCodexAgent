# Spring Boot（確定済み部分）
リレーショナルDBへの操作は原則Spring Data JPA、Hibernate ORM、jakarta.persistence、JpaRepository。modelにエンティティ、repositoryに永続化、serviceに業務処理・原則Transactional境界、controllerに入出力。単純検索はDerived Query Methods、複雑検索はJPQL/Criteria API/Specification。ネイティブSQLはJPAで困難な場合のみ。N+1・不要取得・遅延読み込みに注意。APIは原則DTOに変換。スキーマ変更Flyway、本番Hibernate自動作成・変更禁止。
JDBC/JdbcTemplate/MyBatis/jOOQ等による代替は必要性・JPAで困難な理由を添えた事前承認。非リレーショナルDBは対象外。DB製品・版は個別要件。
Spring BootとJavaの標準バージョンは未確定。新規選定時はユーザー確認を行い、既存プロジェクトの版は維持する。その他の詳細は策定中。

## 入力値検証（Validation）
spring-boot-starter-validationを積極的に導入し、Jakarta Bean Validation（Hibernate Validator）を優先する。依存バージョンはSpring Bootの管理に従う。標準制約（NotNull、NotBlank、NotEmpty、Size、Min、Max、Positive、Email、Pattern等）で表現可能な検証を手動で重複実装しない。Request DTO、ネストしたオブジェクト、コレクション要素、リクエストパラメーター、必要なServiceメソッド・ConfigurationPropertiesに適切な制約を付与する。Validによるカスケード検証、Validatedによる検証グループ・メソッド検証は対象Springのバージョンと適用方式を確認して利用する。標準で表現困難な再利用可能な制約はConstraintValidator等で実装する。DB参照を伴う業務制約はService・DB制約で保証し、認証・認可をValidationで代替しない。検証エラーは統一形式で返し、機密入力値や内部情報を公開しない。正常・異常・境界値をテストする。公式資料: https://docs.spring.io/spring-boot/reference/io/validation.html および https://docs.spring.io/spring-framework/reference/web/webmvc/mvc-controller/ann-validation.html 。対象版の公式文書を参照する。

## リバースプロキシ・TLS終端
Nginx等でTLS終端し、保護された内部区間でSpring BootへHTTP転送する構成を許容する。バックエンドはループバック・専用ネットワーク等に限定し、外部から直接アクセスさせない。公開ホスト名の許可・不正Host拒否、Forwarded/X-Forwarded-*の信頼境界を設計し、クライアント由来の偽装ヘッダーを除去または上書きする。信頼するプロキシからの転送情報のみ利用し、外部HTTPSのURL生成・リダイレクト・Secure Cookie等を正しく扱う。内部区間が信頼できない場合はTLSを維持する。外向きHTTPSの証明書・ホスト名検証は無効化しない。Java規程J15も参照する。
