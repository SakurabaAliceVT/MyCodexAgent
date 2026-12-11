# Go Modules・Toolchain
go.mod/go.sum Git管理、go directiveとtoolchain指定を対象版と整合、公式proxy/sumdb等の検証を維持、private module設定・秘密情報を保護。インストール済み対応安定版のみ、GOTOOLCHAIN=localを作業環境で指定し無断自動取得禁止、go env -w等グローバル設定変更承認。go mod tidyは作業範囲のみ、依存更新は共通規程、go mod verify、再現buildは-mod=readonly等、vendor必要時、go.work必要時・共有範囲明示、replaceローカル絶対path回避、go installによるツール追加承認。
