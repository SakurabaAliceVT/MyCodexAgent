# Python（PY1〜7・PL1・PK1）
CPython、インストール済みサポート対象安定版の最新互換版、x64基本、Python2禁止、PyPy必要時、.venv/venv必須、system Python直接install原則禁止、本体導入更新・既存版変更承認、free-threaded互換確認。
pip標準、uv/Poetry必要時、Conda AI等必要時、PyPI、pyproject.toml、requirements必要時、再現可能固定・lockfile Git、開発依存分離、混在原則禁止、pip-audit、管理方式変更承認、cache/venv除外。
型UpperCamelCase、関数/変数/定数/module/package lowerCamelCase、private相当_、name mangling必要時、特殊/外部API命名優先、4スペース/120/CRLF（実行環境例外）、日本語コメント/docstring、PEP8共通規程整合範囲。
Type Hint積極利用、公開引数/戻り値原則必須、Any原則禁止、標準Optional/Union、Generic/Protocol/TypedDict/dataclass/frozen/Enum、cast最小、type ignore理由、mypy優先/Pyright可、外部入力実行時検証。
クラス責務、composition優先、多重継承必要時、abc/DI/property/decorator/context manager/with/generator、内包表記可読性、lambda簡潔、可変default禁止、global可変原則禁止、製品monkey patch原則禁止、eval/exec原則禁止、動的import必要時。
例外型明示、裸except/BaseException原則禁止、握り潰し禁止、原因chain、独自例外必要時。asyncio/TaskGroup、timeout必須、cancel、I/O asyncio/threading、CPU multiprocessing、concurrent.futures、Lock、loop block禁止、終了解放。
標準pathlib/shutil/json/csv/tomllib/datetime/zoneinfo/decimal/uuid/secrets/hashlib/logging/argparse/re/subprocess/tempfile/dataclasses/enum/collections/itertools/zipfile/sqlite3、信頼できないpickle禁止。
候補FastAPI/Django/Flask/HTTPX/websockets/Pydantic/SQLAlchemy/Alembic/MariaDB Connector/Psycopg/aiosqlite/redis-py/pika/aio-pika/PyYAML/defusedxml/lxml/Click/Typer/structlog/PyJWT/Authlib/argon2-cffi/bcrypt/cryptography/Pillow/OpenCV/NumPy/SciPy/pandas/Polars/openpyxl/pypdf/PyMuPDF/PySide6/tkinter/OpenTelemetry/pytest。標準優先。
配布pyproject.toml、wheel/sdist、setuptools/Hatchling等、実行ファイルPyInstaller優先検討/Nuitka可、native extension必要時、pybind11/ctypes等、systemd/WinSW、外部設定、秘密埋込禁止、graceful shutdown、PyPI公開承認、SemVer、実配布物検証。関連frameworks・AI時domains/ai.md併読。

AI開発はPythonのみで実施する。domains/ai.mdのAI開発言語制限とAI1〜20を適用する。
