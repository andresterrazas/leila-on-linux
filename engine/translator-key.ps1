param([Parameter(Mandatory)][string]$Source)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $Source).Path
$files = @(Get-ChildItem (Join-Path $root 'crates\victory-shader\src') -Recurse -File -Filter '*.rs')
$files += Get-Item (Join-Path $root 'crates\victory-shader\Cargo.toml')
$files += Get-Item (Join-Path $root 'crates\victory-gpu\src\shader_cache.rs')
$files += Get-Item (Join-Path $root 'Cargo.lock')
$files += Get-Item (Join-Path $root 'rust-toolchain.toml')
$entries = $files | ForEach-Object { [pscustomobject]@{ Rel = $_.FullName.Substring($root.Length + 1).Replace('\', '/'); Path = $_.FullName } } | Sort-Object Rel -CaseSensitive
$sha = [System.Security.Cryptography.SHA256]::Create()
$stream = New-Object System.IO.MemoryStream
foreach ($e in $entries) {
    $name = [System.Text.Encoding]::UTF8.GetBytes($e.Rel + "`n")
    $stream.Write($name, 0, $name.Length)
    $bytes = [System.IO.File]::ReadAllBytes($e.Path)
    $stream.Write($bytes, 0, $bytes.Length)
}
$stream.Position = 0
-join ($sha.ComputeHash($stream) | ForEach-Object { $_.ToString('x2') })
