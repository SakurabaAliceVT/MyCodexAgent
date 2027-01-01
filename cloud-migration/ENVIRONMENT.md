# Cloud environment planning: unverified

The formal common test environment in `docs/testDesign.md` is Windows 11 x64. Linux checks are supporting evidence until their formal applicability is established. No installation or execution is authorized by this file.

| Tool | Planning version and check | Official source | Linux / Windows distinction |
| --- | --- | --- | --- |
| Git | Record version: `git --version` | https://git-scm.com/downloads | Path and ACL behavior differs |
| PowerShell | 7: `pwsh --version` | https://learn.microsoft.com/powershell/scripting/install/installing-powershell | Windows security APIs are platform-specific |
| Pester | CI 6.3.0: `Get-Module Pester -ListAvailable` | https://www.powershellgallery.com/packages/Pester/6.3.0 | Windows-specific tests remain Windows-only |
| PSScriptAnalyzer | CI 1.25.0: `Get-Module PSScriptAnalyzer -ListAvailable` | https://www.powershellgallery.com/packages/PSScriptAnalyzer/1.25.0 | Runtime and rule compatibility need verification |
| Python | CI 3.11: `python3 --version` | https://www.python.org/downloads/ | Use an isolated virtual environment |
| PyYAML / coverage / EditorConfig | 6.0.4 / 7.18.0 / 0.17.1 in `requirements-quality.txt`: `python3 -m pip show PyYAML coverage EditorConfig` | https://pypi.org/ | Verify package compatibility and provenance |
| Node.js | CI 22.14.0: `node --version`, `npm --version` | https://nodejs.org/en/download | Desktop and browser availability differs |
| JDK | Java 21 policy baseline: `java -version`, `javac -version` | https://adoptium.net/temurin/releases/ | Test OS-specific behavior separately |
| Maven | Prefer verified Wrapper: `./mvnw --version`; standalone `mvn --version` | https://maven.apache.org/download.cgi | Isolate local repository and configuration; Wrapper may download |
| Gradle | CI 8.10.2; verified Wrapper `./gradlew --version` preferred; standalone `gradle --version` | https://gradle.org/releases/ | Wrapper and dependencies may require approved network |
| CMake / C/C++ | CI CMake 4.2.3: `cmake --version`, `cc --version` | https://cmake.org/download/ | GCC/Clang is not Windows Visual Studio/MSVC |
| Go | CI 1.24.2: `go version` | https://go.dev/dl/ | Isolate module cache |
| Rust | CI 1.85.1: `rustc --version`, `cargo --version` | https://www.rust-lang.org/tools/install | Target and compiler differ by OS |
| .NET | CI 10.0.403: `dotnet --info` | https://dotnet.microsoft.com/download | Platform-specific integrations differ |
| Lua / shell / Flyway | Determine from selected consumer: `lua -v`, `bash --version`, `flyway -v` | https://www.lua.org/download.html ; https://www.gnu.org/software/bash/ ; https://documentation.red-gate.com/flyway | SQL artifact has a specific Linux `/tmp` contract; other behavior is case-specific |
| Codex CLI / Agents / Skills / MCP | Verify actual versions, models, effort and permissions: `codex --version`, `codex mcp list` | https://developers.openai.com/codex/ | Cloud runtime need not match Windows CLI, Desktop or IDE |

Before installation select exact platform and version, obtain approval, verify official checksums/signatures and package provenance, and use isolated caches. Verify wrapper distribution and JAR integrity separately. Version strings and TLS alone do not prove package integrity. Credentials must not appear in scripts or logs. The unexecuted `probe.sh` only looks up names in PATH. Run version checks separately in an approved isolated environment: wrappers, rustup shims and .NET first runs may initialize caches or access a network. MCP listing may expose configuration; inspect output privately before sharing.

Plan separate Development and Acceptance environments, task ownership, credentials and evidence destinations. Confirm actual service controls, available models, network and access boundaries rather than assuming isolation. Cloud environments are documented at https://help.openai.com/en/articles/20001545-using-codex-cloud . OneDrive access and Microsoft Graph permissions require separate consent and explicit transfer authorization: https://learn.microsoft.com/onedrive/developer/rest-api/concepts/permissions_reference .
