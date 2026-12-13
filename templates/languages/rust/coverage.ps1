[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
& cargo llvm-cov --workspace --all-features --fail-under-lines 100 --fail-under-regions 100 --fail-under-functions 100 --html
if ($LASTEXITCODE -ne 0) {
    throw "cargo llvm-cov failed with exit code $LASTEXITCODE."
}
