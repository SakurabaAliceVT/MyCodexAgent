# Worker Service（SV1）
Generic Host/Worker Service、Microsoft.Extensions.Hosting.WindowsServices/SCM等WindowsサービスAPI必須、WinSW禁止、Linux systemd/Hosting.Systemd、最小権限、Windows実行アカウントはユーザー指定、未指定確認、サービス名/依存/起動方式明確化、CancellationToken正常停止、異常終了code/log、運用基盤再起動、多重防止必要時、Event Log必要時、登録削除/権限変更/既存停止再起動事前承認、外部設定秘密、適切OS data領域、実サービス検証。
