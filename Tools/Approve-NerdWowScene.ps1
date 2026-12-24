[CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'Uma')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Uma')][ValidatePattern('^[a-z0-9_]+$')][string]$Cena,
    [Parameter(ParameterSetName = 'Uma')][ValidatePattern('^[a-z0-9_]+$')][string]$Tema = 'nerdistorias',
    [Parameter(ParameterSetName = 'Uma')][ValidateRange(1, 500)][int]$Texto = 100,
    # 0.59.0: aprova de uma vez todas as cenas pendentes do último relatório (aguardando aprovação e reaprovar), menos
    # as de -Pular. Padrão de -Pular: as cenas de pergaminho e do comércio antigo, que não recebem referência nova
    # (Dev/Decisões-confirmadas.md, "Visual de pergaminho descontinuado"). -Pular @() não pula nenhuma.
    [Parameter(Mandatory, ParameterSetName = 'Pendentes')][switch]$Pendentes,
    [Parameter(ParameterSetName = 'Pendentes')][string[]]$Pular = @('vendedor','conversa','missao_oferta','missao_progresso','missao_conclusao'),
    [Parameter(ParameterSetName = 'Pendentes')][string]$Relatorio,
    [Parameter(ParameterSetName = 'Pendentes')][switch]$SemLeitor,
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
# Estados do comparador que esperam aprovação (Compare-NerdWowShots.ps1). Reprovado e erro não entram: pedem revisão.
$PendingStates = @('aguardando aprovação', 'reaprovar')

# Pares pendentes do relatório, lido em UTF-8 (no Windows PowerShell 5.1, Get-Content sem -Encoding troca o acento de
# "aguardando aprovação" e nenhum par seria achado).
function Get-PendingPairs([string]$ReportFile, [string[]]$Skip) {
    $Skip = @($Skip | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if (-not [IO.File]::Exists($ReportFile)) { throw "Relatório não encontrado: '$ReportFile'. Rode Read-NerdWowSelfTest.ps1 primeiro." }
    $report = [IO.File]::ReadAllText($ReportFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    if (-not $report.PSObject.Properties['pairs']) { throw "Relatório sem a lista de pares: '$ReportFile'." }
    $pending = @($report.pairs | Where-Object { $_ -and $PendingStates -contains $_.status -and $Skip -notcontains $_.scene })
    $skipped = @($report.pairs | Where-Object { $_ -and $PendingStates -contains $_.status -and $Skip -contains $_.scene })
    return [pscustomobject]@{ version = $report.version; pending = $pending; skipped = $skipped }
}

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
$reader = Join-Path $PSScriptRoot 'Read-NerdWowSelfTest.ps1'

# Uma referência: o print da última execução para a cena, o tema e o tamanho de texto. Conta em $script:approved
# (um valor de retorno se misturaria às mensagens de Write-Output).
function Approve-Shot($Run, [string]$Scene, [string]$Theme, [int]$Size) {
    $shots = @($Run.shots | Where-Object {
        $_.scene -eq $Scene -and $_.theme -eq $Theme -and $_.PSObject.Properties['textSize'] -and $_.textSize -eq $Size
    })
    if ($shots.Count -ne 1) { throw "Esperado um print de $Scene/$Theme/$Size na última execução. Encontrados: $($shots.Count)." }
    $shot = $shots[0]
    $extension = [IO.Path]::GetExtension($shot.file)
    if ($extension -notmatch '^\.(jpe?g|png)$') { throw 'Use um print em JPG ou PNG.' }
    if ($Run.version -notmatch '^\d+\.\d+\.\d+$') { throw 'A execução tem uma versão inválida.' }
    # 0.59.2: só um print na escala de referência (uiScale 0,64, Processos/Autoteste.md) vira referência; a escala
    # fica registrada com ela e o comparador recusa comparar escalas diferentes.
    $scale = if ($shot.PSObject.Properties['uiScale']) { $shot.uiScale -as [double] }
    if ($null -eq $scale) { throw "Escala diferente: o print de $Scene/$Theme/$Size% não tem escala registrada (autoteste anterior à 0.59.2). Rode o autoteste de novo." }
    if ([Math]::Abs($scale - 0.64) -ge 0.0005) {
        throw ("Escala diferente: o print de $Scene/$Theme/$Size% saiu em uiScale {0} e a referência é feita em 0.64. Rode o autoteste fora de combate." -f $scale.ToString('0.####', [Globalization.CultureInfo]::InvariantCulture))
    }
    # 0.59.3: e só com a Escala da interface do NerdWow em 80%, a das referências.
    $nerd = if ($shot.PSObject.Properties['interfaceScale']) { $shot.interfaceScale -as [int] }
    if ($null -eq $nerd) { throw "Escala diferente: o print de $Scene/$Theme/$Size% não tem a Escala da interface registrada (autoteste anterior à 0.59.3). Rode o autoteste de novo." }
    if ($nerd -ne 80) { throw "Escala diferente: o print de $Scene/$Theme/$Size% saiu com a Escala da interface em $nerd% e a referência é feita em 80%." }
    $name = "$Scene-$Theme-$Size-$($Run.version)-$([guid]::NewGuid().ToString('N'))$extension"
    $target = Get-VisualReferencePath $ReferenceDir $name
    Write-Output "Print selecionado: $($shot.file) · NerdWow $($Run.version) · $Scene/$Theme/$Size%"
    if (-not $PSCmdlet.ShouldProcess($ApprovedFile, "Aprovar $Scene/$Theme/$Size% do NerdWow $($Run.version)")) { return }
    Add-Type -AssemblyName System.Drawing
    $image = [Drawing.Image]::FromFile($shot.file)
    $image.Dispose()
    $reservation = [IO.FileStream]::new("$ApprovedFile.lock.tmp",[IO.FileMode]::OpenOrCreate,
        [IO.FileAccess]::Write,[IO.FileShare]::None,4096,[IO.FileOptions]::DeleteOnClose)
    try {
        $registry = [IO.File]::ReadAllText($ApprovedFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($registry.schemaVersion -ne 1) { throw 'Versão do registro de referências inválida.' }
        $rect = if ($shot.PSObject.Properties['rect']) { $shot.rect }
        $entry = [ordered]@{ scene=$Scene; theme=$Theme; textSize=$Size; version=$Run.version; file=$name; rect=$rect; uiScale=$scale; interfaceScale=$nerd }
        $registry.scenes = @($registry.scenes | Where-Object {
            $_ -and -not ($_.scene -eq $Scene -and $_.theme -eq $Theme -and $_.textSize -eq $Size)
        }) + @($entry)
        New-Item -ItemType Directory -Path $ReferenceDir -Force | Out-Null
        [IO.File]::Copy($shot.file, $target, $false)
        try { Write-VisualJson $ApprovedFile $registry }
        catch { [IO.File]::Delete($target); throw }
    } finally { $reservation.Dispose() }
    Write-Output "Referência registrada em $target"
    $script:approved++
    $script:approvedNames += "$Scene/$Theme/$Size%"
}

$approved = 0
$approvedNames = @()
try {
    if ($Pendentes) {
        if (-not $Relatorio) { $Relatorio = Join-Path $PSScriptRoot 'Compare\ultimo-relatorio.json' }
        $list = Get-PendingPairs ([IO.Path]::GetFullPath($Relatorio)) $Pular
        Write-Output ("Cenas pendentes a aprovar: {0} (puladas: {1}{2})" -f $list.pending.Count, $list.skipped.Count,
            $(if ($list.skipped.Count) { ' — ' + ((@($list.skipped | ForEach-Object { $_.scene }) | Sort-Object -Unique) -join ', ') } else { '' }))
    }
    if (-not $Pendentes -or $list.pending.Count -gt 0) {
        $output = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader @readerArgs 2>&1)
        if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($inputFile)) { throw ($output -join "`n") }
        $run = [IO.File]::ReadAllText($inputFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($Pendentes) {
            if ($list.version -and $list.version -ne $run.version) {
                throw "O relatório é do NerdWow $($list.version) e os prints da última execução são do $($run.version). Rode Read-NerdWowSelfTest.ps1 de novo."
            }
            foreach ($pair in $list.pending) {
                Approve-Shot $run $pair.scene $pair.theme ([int]$pair.textSize)
            }
        } else { Approve-Shot $run $Cena $Tema $Texto }
    }
} finally {
    if ($Pendentes -and (Get-Variable list -Scope Script -ErrorAction SilentlyContinue)) {
        $skippedNames = @($list.skipped | ForEach-Object { "$($_.scene)/$($_.theme)/$($_.textSize)%" })
        Write-Output ("Puladas ({0}): {1}" -f $skippedNames.Count, ($skippedNames -join ', '))
        Write-Output ("Aprovadas ({0}): {1}" -f $approvedNames.Count, ($approvedNames -join ', '))
    }
    foreach ($name in 'entrada.json','ultimo-relatorio.md','ultimo-relatorio.json') {
        $file = Join-Path $work $name
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
    if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work) }
}
if ($Pendentes) {
    Write-Output "Total aprovado: $approved de $($list.pending.Count) cena(s) pendente(s)."
    # Leitura completa no fim: o relatório passa a mostrar as cenas aprovadas.
    if (-not $SemLeitor -and $approved -gt 0 -and -not $WhatIfPreference) {
        $readerFull = @('-RetailPath', $RetailPath)
        if ($Account) { $readerFull += @('-Account', $Account) }
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader @readerFull
    }
}
