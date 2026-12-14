# Framework template verification samples

These small fixtures exercise configuration consumption and ignore behavior; they are not application scaffolds.

## Pester

With Pester 6.3.0 available, run from `docs/verification/samples/frameworks/pester`:

```powershell
$data = Import-PowerShellDataFile ./Pester.config.psd1
$configuration = [PesterConfiguration]$data
Invoke-Pester -Configuration $configuration
```

The fixture has one passing and one rejecting test and measures `src/Greeting.psm1` at 100% for the measured Pester command coverage.

## Playwright

The fixture pins `@playwright/test` 1.66.0 in its isolated package manifest and lockfile. The package version and Node 24 compatibility were checked against the official Playwright installation guide and npm package metadata. In this fixture, run `npm ci`, `npx playwright install chromium`, then `npm run test:e2e`. The config discovered and ran one browser test against Chromium 160.0.8195.19 on this Windows 11 machine.

## Unity and Minecraft MOD ignore fragments

Run `pwsh -NoProfile -File docs/verification/samples/frameworks/Test-IgnoreFragments.ps1` from the repository root. It creates disposable Git repositories under the system temporary directory, checks that build/cache files are ignored, checks that Unity `.meta`, package/project settings, and Minecraft wrapper/source files remain visible, and removes the fixtures afterward.

## Docker

The Docker fixture includes the actual `.dockerignore` template, a minimal `FROM scratch` context probe, and a harmless `.env` sentinel. With a Linux Docker engine running from the repository root, run:

```powershell
$image = 'mycodexagent-dockerignore-fixture:local'
$container = $null
docker build --tag $image docs/verification/samples/frameworks/docker
$container = docker create $image
$visible = Join-Path $env:TEMP 'mycodexagent-docker-visible.txt'
$ignored = Join-Path $env:TEMP 'mycodexagent-docker-ignored.txt'
docker cp "${container}:/context/visible.txt" $visible
if ($LASTEXITCODE -ne 0 -or (Get-Content $visible -Raw) -notmatch 'public fixture') { throw 'The visible build-context fixture is missing or changed.' }
docker cp "${container}:/context/.env" $ignored 2>$null
if ($LASTEXITCODE -eq 0) { throw 'The .env sentinel leaked into the image.' }
docker rm $container
docker image rm $image
Remove-Item -LiteralPath $visible,$ignored -Force -ErrorAction SilentlyContinue
```

Check the copied visible fixture's content, then remove it. Docker Desktop's Linux engine was unavailable during this run, so this consumer test remains unverified. Use a disposable local image/container only; this fixture has no external base image, service, or network dependency.

Unity Editor and Minecraft client/server behavior are not tested by Git ignore checks; those engine/runtime tests still require their specified versions and isolated environments.
