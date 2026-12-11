# Go HTTP・Web共通規程
net/http標準優先、必要時Gin第一候補/Chi/Echo等/Fiber互換性確認。Router/Middleware、Handler HTTP入出力、Service業務、Repository DB、DTO分離、直接DB禁止、不要抽象化回避。encoding/json、validator、RFC9457、OpenAPI、開発docs UI・本番非公開/認証、OAuth/認可既定拒否、WAF確認責務分担、CORS/CSRF/size/rate制限、Nginx・保護内部TLS終端、信頼proxy、http.Server timeout/Shutdown、HttpClient再利用・context/timeout・body Close、slog構造化・trace/health、秘密外部化、httptestと実通信検証。
