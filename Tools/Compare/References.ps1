# Referências locais do autoteste visual.
function Get-VisualReferenceRoot([string]$Directory) {
    if (-not $Directory) { $Directory = $env:NERDWOW_REFERENCIAS }
    if (-not $Directory) { $Directory = Join-Path $PSScriptRoot 'Referencias' }
    return [IO.Path]::GetFullPath($Directory)
}

function Get-VisualReferencePath([string]$Root, [string]$Relative) {
    if (-not $Relative -or [IO.Path]::IsPathRooted($Relative) -or $Relative -match ':') {
        throw "Caminho de referência inválido: '$Relative'."
    }
    $prefix = $Root.TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    $path = [IO.Path]::GetFullPath((Join-Path $Root $Relative))
    if (-not $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Referência fora da pasta configurada: '$Relative'."
    }
    return $path
}

function Write-VisualJson([string]$Path, $Value) {
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $Value -Depth 10), [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temp, $Path) }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}
