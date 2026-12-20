[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9_]+$')][string]$Cena,
    [ValidatePattern('^[a-z0-9_]+$')][string]$Tema = 'nerdistorias',
    [ValidateRange(1, 500)][int]$Texto = 100,
    [string]$ReferenceDir,
    [string]$ApprovedFile,
    # 0.56.2: sem caminho fixo (GamePath.ps1: parâmetro, Tools\local.json ou registro do Windows).
    [string]$RetailPath,
    [string]$Account
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Compare\References.ps1')
. (Join-Path $PSScriptRoot 'GamePath.ps1')
$game = Resolve-NerdWowRetailPath -RetailPath $RetailPath
Write-Output "Pasta do jogo: $($game.Path) (origem: $($game.Source))"
$RetailPath = $game.Path
if (-not $ApprovedFile) { $ApprovedFile = Join-Path $PSScriptRoot 'Compare\aprovados.json' }
$ApprovedFile = [IO.Path]::GetFullPath($ApprovedFile)
$ReferenceDir = Get-VisualReferenceRoot $ReferenceDir
$work = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-approve-' + [guid]::NewGuid().ToString('N'))
$inputFile = Join-Path $work 'entrada.json'
$readerArgs = @('-RetailPath', $RetailPath, '-SomenteCapturas', '-CompareOutDir', $work, '-CompareReportDir', $work)
if ($Account) { $readerArgs += @('-Account', $Account) }
try {
    $reader = Join-Path $PSScriptRoot 'Read-NerdWowSelfTest.ps1'
    $output = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader @readerArgs 2>&1)
    if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($inputFile)) { throw ($output -join "`n") }
    $run = [IO.File]::ReadAllText($inputFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $shots = @($run.shots | Where-Object {
        $_.scene -eq $Cena -and $_.theme -eq $Tema -and $_.PSObject.Properties['textSize'] -and $_.textSize -eq $Texto
    })
    if ($shots.Count -ne 1) { throw "Esperado um print de $Cena/$Tema/$Texto na última execução. Encontrados: $($shots.Count)." }
    $shot = $shots[0]
    $extension = [IO.Path]::GetExtension($shot.file)
    if ($extension -notmatch '^\.(jpe?g|png)$') { throw 'Use um print em JPG ou PNG.' }
    if ($run.version -notmatch '^\d+\.\d+\.\d+$') { throw 'A execução tem uma versão inválida.' }
    $name = "$Cena-$Tema-$Texto-$($run.version)-$([guid]::NewGuid().ToString('N'))$extension"
    $target = Get-VisualReferencePath $ReferenceDir $name
    Write-Output "Print selecionado: $($shot.file) · NerdWow $($run.version) · $Cena/$Tema/$Texto%"
    if ($PSCmdlet.ShouldProcess($ApprovedFile, "Aprovar $Cena/$Tema/$Texto% do NerdWow $($run.version)")) {
        Add-Type -AssemblyName System.Drawing
        $image = [Drawing.Image]::FromFile($shot.file)
        $image.Dispose()
        $reservation = [IO.FileStream]::new("$ApprovedFile.lock.tmp",[IO.FileMode]::OpenOrCreate,
            [IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::DeleteOnClose)
        try {
            $registry = [IO.File]::ReadAllText($ApprovedFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($registry.schemaVersion -ne 1) { throw 'Versão do registro de referências inválida.' }
            $rect = if ($shot.PSObject.Properties['rect']) { $shot.rect }
            $entry = [ordered]@{ scene=$Cena; theme=$Tema; textSize=$Texto; version=$run.version; file=$name; rect=$rect }
            $registry.scenes = @($registry.scenes | Where-Object {
                $_ -and -not ($_.scene -eq $Cena -and $_.theme -eq $Tema -and $_.textSize -eq $Texto)
            }) + @($entry)
            New-Item -ItemType Directory -Path $ReferenceDir -Force | Out-Null
            [IO.File]::Copy($shot.file, $target, $false)
            try { Write-VisualJson $ApprovedFile $registry }
            catch { [IO.File]::Delete($target); throw }
        } finally { $reservation.Dispose() }
        Write-Output "Referência registrada em $target"
    }
} finally {
    foreach ($name in 'entrada.json','ultimo-relatorio.md','ultimo-relatorio.json') {
        $file = Join-Path $work $name
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
    if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work) }
}
