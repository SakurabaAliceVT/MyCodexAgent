# OAuth 2.0 / OpenID Connect 共通規程
## A 基本
OAuth 2.0を認可、OIDCをユーザー認証に利用。Client、Resource Server、Authorization Serverの役割を分離。標準ライブラリ優先、独自プロトコル実装原則禁止。Keycloak等の外部基盤は要件に応じ許容。対象プロバイダーとRFC 9700、9068等の公式文書を参照。
## B Grant
Authorization Codeをユーザー関与時の標準としPKCE原則必須、S256。Client Credentialsはサービス間、Refresh Tokenは必要時、Device Authorizationは入力制限端末等で利用可。Implicit、Resource Owner Password Credentials、独自Grant Typeは使用禁止。
## C トークン
自社発行Access TokenはJWTとサーバー側ユーザー情報照会を組み合わせるハイブリッド型を標準とする。JWTのsubには内部ユーザー固有IDとは別の暗号学的に安全で推測・復元困難なトークン用識別子を格納。ユーザー名、メール、内部固有ID、個人情報、Role/Authority等のユーザー属性はJWTに格納禁止。標準プロトコル上必要なclaim（iss、sub、aud、exp、iat、jti、client_id、必要なscope等）は許容。RFC 9068準拠時はtyp等の必須項目も遵守。Client Credentialsではユーザーの代わりにクライアントを識別し、ユーザー認証と混同しない。外部プロバイダー発行トークンは当該仕様に従い、不要な属性を再公開しない。
JWT検証後に信頼されたサーバー側で識別子からユーザー・現在の権限・状態を取得。内部IDとの対応は非公開、一意制約を設け、異なるユーザーへの再割当禁止。取得した現在の権限とトークンscopeの双方を満たす場合のみ許可。未登録・無効・停止・削除・失効時は拒否、照会障害時はfail closed。キャッシュ利用時も失効・権限変更の整合性を確保。JWT署名は非対称鍵優先、RS256/ES256等、alg none禁止。Access Token標準15分、Refresh Token初期推奨30日（要件で調整）。Rotation原則有効、再利用検知積極実装、標準Revocation等を利用。永続化は必要性と安全性に応じ設計。トークンログ・URL格納禁止、ID TokenをAPI用に使用禁止、JWTに機密情報を含めない。
## D 検証
許可アルゴリズム、署名、iss、aud、exp、存在時nbf、scopeを検証、Clock Skew標準60秒。JWKS優先、鍵更新対応。外部Opaque Token利用時はIntrospection。デコードのみで認証禁止。
## E クライアント
アプリ単位Client ID、独立Secret、Public ClientにSecretを持たせない、Confidential Clientは認証必須。private_key_jwt/mTLS/client_secret_basic等を選択。Secret埋込禁止、Redirect URI事前登録・完全一致（標準上の例外は仕様に従う）、ワイルドカード原則禁止。最小scope、環境別登録、個別無効化、動的登録は必要時のみ。
## F Web
BFF優先検討、SPA直接はCode+PKCE。localStorage原則禁止、sessionStorage原則回避、CookieはHttpOnly/Secure原則必須、SameSite適切設定、認証方式に応じCSRF対策。state照合、OIDC nonce照合。ログアウトはローカルセッション破棄と必要な失効、OIDC標準ログアウト優先。
## G 認可サーバー
クライアント・認可情報永続化、必要な同意情報永続化、本番InMemory原則禁止。秘密鍵はKMS/KeyStore等で安全管理、本番起動時の再生成禁止、旧トークン期間を考慮しローテーション。標準Discovery、JWKSは公開鍵のみ、Token Endpointのレート制限・認証、認可・失効・登録変更等の監査。ユーザー認証方式は要件で決定。Subjectは発行者の名前空間で一意・不変の識別子（内部IDを公開しない）。
## H セキュリティ
公開Endpoint HTTPS必須、Nginx等TLS終端と保護された内部HTTP許容、公開Issuer明示、信頼済みプロキシからの転送ヘッダーのみ、Open Redirect禁止、Code短時間・一度限り、不要な内部情報非公開、リプレイ対策必須、高セキュリティ時DPoP/mTLS検討。外部アカウント紐付けは検証済みiss+sub、メールのみで統合原則禁止。
## I テスト
正常フロー、期限切れ、不正署名、iss/aud不一致、scope不足、Refresh Token再利用、Redirect URI改ざん、鍵更新、失効方式、識別子照会失敗、ユーザー停止/権限変更、サービス主体とユーザー主体の区別を検証。外部プロバイダーのモックと実環境を区別、実Secret埋込禁止。
参考: https://www.rfc-editor.org/rfc/rfc9700.html 、https://www.rfc-editor.org/rfc/rfc9068.html
