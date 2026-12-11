# Cテスト（CT1・CTest1）
AAA、独立性、順序依存原則禁止、tests/、実製品コードリンク、内部関数は公開API経由、正常異常境界、資源解放・並行処理、架空再現可能データ、時刻乱数制御、単体外部通信モック・結合実連携、CTest、Debug/Release、100%目標と未達報告、無効化事前承認、Sanitizer積極利用。
cmocka/Unity Test Framework優先順位なし、cmocka標準モック/CMock等、Setup/Teardown、NULL・ポインター契約、バッファー境界/容量/終端、必要時確保失敗注入、エラーコード正常異常、iutest/GoogleTestによるC APIテスト可、必要時C/C++双方ABI検証、外部入力ファジング検討、未定義動作Sanitizer検証。
