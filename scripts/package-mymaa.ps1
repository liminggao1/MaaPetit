param(
    [ValidateSet('Auto', 'Required', 'Skip')]
    [string]$InstallerMode = 'Required'
)

$ErrorActionPreference = 'Stop'
$keyFile = Join-Path $env:LOCALAPPDATA 'mymaa\signing\integrity.dpapi'
if (-not (Test-Path -LiteralPath $keyFile -PathType Leaf)) {
    throw "Missing mymaa signing key for this Windows account: $keyFile"
}
if ($env:INTEGRITY_SIGNING_KEY) {
    throw 'Unset INTEGRITY_SIGNING_KEY before using the local mymaa signer.'
}

$previousPath = $env:PATH
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    $nodeVersion = (Get-Content -LiteralPath '.node-version' -Raw).Trim()
    $nodeHome = Join-Path $PWD ".build\toolchains\node-v$nodeVersion-win-x64"
    if (Test-Path -LiteralPath (Join-Path $nodeHome 'node.exe')) {
        $env:PATH = "$nodeHome;$previousPath"
    }
    if ((node --version) -ne "v$nodeVersion") {
        throw "Release builds require Node.js v$nodeVersion."
    }
    & "$PSScriptRoot\build.ps1" -Action Build

    # Decrypt only for the packaging step, never for frontend or Cargo subprocesses.
    $pem = [Security.Cryptography.ProtectedData]::Unprotect(
        [IO.File]::ReadAllBytes($keyFile), $null, 'CurrentUser')
    try {
        [Text.Encoding]::ASCII.GetString($pem) |
            uv run --no-project python scripts/release.py package --mymaa-key-stdin --installer $InstallerMode.ToLowerInvariant()
        if ($LASTEXITCODE -ne 0) { throw "mymaa packaging failed ($LASTEXITCODE)" }
    } finally {
        [Array]::Clear($pem, 0, $pem.Length)
    }
} finally {
    $env:PATH = $previousPath
    Pop-Location
}
