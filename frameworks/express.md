# Express（EX1・EX2）
最新安定版、TypeScript、MVC、Router、Controller HTTP、Service業務、Repository DB、Modelデータ、Middleware共通通信・認証検証、Prisma優先、Ajv積極利用（利用不能時Zod）、Request/Response DTO分離。共通エラーミドルウェア、RFC9457 Problem Details優先、OpenAPI、開発Swagger UI積極利用・本番原則非公開または認証。DIコンストラクター/Factory、コンテナ必要時、ControllerからDB直接禁止。app.ts構築/server.ts起動分離。
Helmet等、最小CORS、認証方式に応じCSRF、共通OAuth・ハイブリッドJWT/jose、認証認可の責務分離、WAF有無・重複防止、Nginx推奨・TLS終端可、trust proxy信頼範囲明示、サイズ/Rate Limit責務分担、Cookie HttpOnly/Secure/SameSite、必要時session・本番共有可能なstore、Pino構造化ログ、必要時health/OTel、内部エラー非公開、upload容量形式内容保存先検証、HTTP/WS/DB graceful shutdown、Jest/Supertest。
