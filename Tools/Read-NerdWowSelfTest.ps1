[CmdletBinding()]
param(
    # 0.56.2: sem caminho fixo (GamePath.ps1: parâmetro, Tools\local.json ou registro do Windows).
    [string]$RetailPath,
    [string]$Account,
    [string]$SavedVariablesFile,
    [string]$TaintLogFile,
    [string]$AddOnTocFile,
    [string]$ScreenshotsPath,
    [switch]$NoCompare,
    [switch]$NoMockupCapture,
    [string]$CompareOutDir,
    [string]$CompareReportDir,
    [string]$ApprovedFile,
    [string]$ReferenceDir,
    [switch]$SomenteCapturas,
    [switch]$ListarPrintsSemCarimbo,
    [switch]$LimparPrintsAntigos
)

# Lê o resultado de /nerdwow autoteste e do sentinela passivo. O WoW grava o relatório no próximo /reload
# ou ao sair do personagem; o leitor avisa quando há prints mais novos que a última gravação (relatório
# ainda não gravado). A comparação concluída limpa capturas históricas
# comprovadas. O arquivo de SavedVariables é interpretado como literal Lua
# (tabelas, textos, números, booleanos); nada dele é executado.
# Prints: cada cena da última execução é ligada ao arquivo WoWScrnShot_<MMDDYY_HHMMSS> que o cliente
# gravou em Screenshots (a rodada atual fica disponível para aprovação). Em seguida, o Compare-NerdWowShots.ps1
# aplica a régua das referências aprovadas e mede a distância do mockup em separado. -NoCompare permite uma
# leitura de diagnóstico, mas impede a aprovação de uma execução com prints para comparar.
# Saída: 0 aprovado, 1 reprovado, 2 relatório ausente, ilegível ou ainda não gravado.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Analisador de literal Lua ---------------------------------------------------------------------
$script:text = ''
$script:at = 0

function Skip-Blank {
    while ($script:at -lt $script:text.Length) {
        $c = $script:text[$script:at]
        if ([char]::IsWhiteSpace($c)) { $script:at++; continue }
        if ($c -eq '-' -and $script:at + 1 -lt $script:text.Length -and $script:text[$script:at + 1] -eq '-') {
            $end = $script:text.IndexOf("`n", $script:at)
            $script:at = if ($end -lt 0) { $script:text.Length } else { $end + 1 }
            continue
        }
        break
    }
}

function Stop-Parse([string]$Reason) {
    throw "Literal Lua inválido na posição $($script:at): $Reason"
}

function Read-LuaString {
    $quote = $script:text[$script:at]
    $script:at++
    $bytes = New-Object System.Collections.Generic.List[byte]
    $utf8 = New-Object Text.UTF8Encoding($false)
    while ($true) {
        if ($script:at -ge $script:text.Length) { Stop-Parse 'texto sem fim' }
        $c = $script:text[$script:at]
        if ($c -eq $quote) { $script:at++; break }
        if ($c -eq '\') {
            $script:at++
            $e = $script:text[$script:at]
            switch -CaseSensitive ($e) {
                'n' { $bytes.Add(10); $script:at++ }
                't' { $bytes.Add(9); $script:at++ }
                'r' { $bytes.Add(13); $script:at++ }
                'a' { $bytes.Add(7); $script:at++ }
                'b' { $bytes.Add(8); $script:at++ }
                'f' { $bytes.Add(12); $script:at++ }
                'v' { $bytes.Add(11); $script:at++ }
                "`n" { $bytes.Add(10); $script:at++ }
                default {
                    if ([char]::IsDigit($e)) {
                        $digits = ''
                        while ($digits.Length -lt 3 -and $script:at -lt $script:text.Length -and [char]::IsDigit($script:text[$script:at])) {
                            $digits += $script:text[$script:at]; $script:at++
                        }
                        $value = [int]$digits
                        if ($value -gt 255) { Stop-Parse 'escape decimal maior que 255' }
                        $bytes.Add([byte]$value)
                    } else {
                        foreach ($b in $utf8.GetBytes([string]$e)) { $bytes.Add($b) }
                        $script:at++
                    }
                }
            }
            continue
        }
        foreach ($b in $utf8.GetBytes([string]$c)) { $bytes.Add($b) }
        $script:at++
    }
    return $utf8.GetString($bytes.ToArray())
}

$numberPattern = [regex]'\G-?(?:0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?|inf|nan)'
$namePattern = [regex]'\G[A-Za-z_][A-Za-z0-9_]*'

function Read-LuaValue {
    Skip-Blank
    if ($script:at -ge $script:text.Length) { Stop-Parse 'valor ausente' }
    $c = $script:text[$script:at]
    if ($c -eq '{') { return , (Read-LuaTable) }
    if ($c -eq '"' -or $c -eq "'") { return (Read-LuaString) }
    $m = $numberPattern.Match($script:text, $script:at)
    if ($m.Success) {
        $script:at += $m.Length
        $raw = $m.Value
        if ($raw -match 'inf$') { if ($raw.StartsWith('-')) { return [double]::NegativeInfinity } return [double]::PositiveInfinity }
        if ($raw -match 'nan$') { return [double]::NaN }
        if ($raw -match '^-?0[xX]') { $v = [Convert]::ToInt64($raw.TrimStart('-').Substring(2), 16); if ($raw.StartsWith('-')) { $v = -$v }; return [double]$v }
        return [double]::Parse($raw, [Globalization.CultureInfo]::InvariantCulture)
    }
    $m = $namePattern.Match($script:text, $script:at)
    if ($m.Success) {
        $script:at += $m.Length
        switch -CaseSensitive ($m.Value) {
            'true' { return $true }
            'false' { return $false }
            'nil' { return $null }
        }
        Stop-Parse "nome inesperado '$($m.Value)'"
    }
    Stop-Parse "caractere inesperado '$c'"
}

# Tabela Lua vira Hashtable; chaves inteiras ficam como [int] e Get-List devolve a parte de lista.
function Read-LuaTable {
    $script:at++
    $table = @{}
    $next = 1
    while ($true) {
        Skip-Blank
        if ($script:at -ge $script:text.Length) { Stop-Parse 'tabela sem fim' }
        if ($script:text[$script:at] -eq '}') { $script:at++; break }
        if ($script:text[$script:at] -eq '[') {
            $script:at++
            $key = Read-LuaValue
            Skip-Blank
            if ($script:text[$script:at] -ne ']') { Stop-Parse "esperado ']'" }
            $script:at++
            Skip-Blank
            if ($script:text[$script:at] -ne '=') { Stop-Parse "esperado '='" }
            $script:at++
            $value = Read-LuaValue
            if ($key -is [double] -and $key -eq [math]::Floor($key)) { $key = [int64]$key }
            $table[$key] = $value
        } else {
            $m = $namePattern.Match($script:text, $script:at)
            $after = if ($m.Success) { $script:text.IndexOf('=', $script:at + $m.Length) } else { -1 }
            if ($m.Success -and $after -ge 0 -and $script:text.Substring($script:at + $m.Length, $after - $script:at - $m.Length).Trim() -eq '' -and $m.Value -notin 'true', 'false', 'nil') {
                $script:at = $after + 1
                $table[$m.Value] = Read-LuaValue
            } else {
                $table[[int64]$next] = Read-LuaValue
                $next++
            }
        }
        Skip-Blank
        if ($script:at -lt $script:text.Length -and ($script:text[$script:at] -eq ',' -or $script:text[$script:at] -eq ';')) { $script:at++ }
    }
    return , $table
}

# Valor da raiz `Name = ...` no topo do arquivo, ou $null se a raiz não foi gravada.
function Read-LuaRoot([string]$Content, [string]$Name) {
    $m = [regex]::Match($Content, '(?m)^' + [regex]::Escape($Name) + '\s*=\s*')
    if (-not $m.Success) { return $null }
    $script:text = $Content
    $script:at = $m.Index + $m.Length
    return , (Read-LuaValue)
}

# Parte de lista (1..n) de uma tabela Lua; use sempre como @(Get-List ...).
function Get-List($Table) {
    if ($Table -isnot [hashtable]) { return }
    for ($i = 1; $Table.ContainsKey([int64]$i); $i++) { Write-Output -NoEnumerate $Table[[int64]$i] }
}
function Get-Field($Table, [string]$Key) {
    if ($Table -is [hashtable] -and $Table.ContainsKey($Key)) { return $Table[$Key] }
    return $null
}
function Format-Number($Value) {
    if ($null -eq $Value) { return '?' }
    if ($Value -is [double] -and $Value -eq [math]::Floor($Value)) { return ([int64]$Value).ToString() }
    return ([double]$Value).ToString('0.##', [Globalization.CultureInfo]::InvariantCulture)
}
function Format-Time($Epoch) {
    if ($Epoch -isnot [double]) { return '?' }
    return [DateTimeOffset]::FromUnixTimeSeconds([int64]$Epoch).ToLocalTime().ToString('dd/MM/yyyy HH:mm:ss')
}

# Última comparação legível pelo planejador. Só contém metadados dos pares e as medidas do comparador.
. (Join-Path $PSScriptRoot 'Compare\References.ps1')
. (Join-Path $PSScriptRoot 'GamePath.ps1')
if (-not $ApprovedFile) { $ApprovedFile = Join-Path $PSScriptRoot 'Compare\aprovados.json' }
$ReferenceDir = Get-VisualReferenceRoot $ReferenceDir

# 0.55.1: o relatório é gravado assim que a execução é lida (-Quiet, motivo "leitura em andamento") e de novo no fim, em
# qualquer saída (finally). Antes, a primeira gravação só acontecia ao iniciar a comparação: uma leitura interrompida antes
# dela (Ctrl+C, janela fechada) deixava o relatório da execução anterior no lugar sem nenhum aviso.
function Write-LatestComparison($Run, [int]$Code, [string]$OutputDir, [string]$ReportDir, [object[]]$MissingPairs, [string]$Reason, [switch]$Quiet) {
    $utf8 = [Text.UTF8Encoding]::new($false)
    $pairs = @()
    $checkpointPath = $null
    $checkpoint = $null
    if ($OutputDir) {
        $checkpointPath = Join-Path $OutputDir 'progresso.json'
        if ([IO.File]::Exists($checkpointPath)) {
            $checkpoint = [IO.File]::ReadAllText($checkpointPath, $utf8) | ConvertFrom-Json
            $pairs = @($checkpoint.pairs)
        }
    }
    $pairs += $MissingPairs
    $status = switch ($Code) { 0 {'aprovado'} 1 {'reprovado'} default {'comparação não concluída'} }
    if ($Code -eq 0 -and @($pairs | Where-Object { $_.status -in 'aguardando aprovação','reaprovar' }).Count) { $status = 'aguardando aprovação' }
    if (@($MissingPairs | Where-Object status -eq 'reprovado').Count -gt 0 -and $Code -eq 0) { $status='reprovado' }
    $report = [ordered]@{ schemaVersion = 1; generatedAt = (Get-Date).ToString('o');
        version = Get-Field $Run 'version'; startedAt = Format-Time (Get-Field $Run 'startedAt');
        status = $status; reason = $Reason; checkpointFile = $checkpointPath
        progress = $(if ($checkpoint) { "$($checkpoint.stage) · $($checkpoint.scene) ($($checkpoint.index)/$($checkpoint.total)) · $($checkpoint.updatedAt) $($checkpoint.reason)" })
        evidence = $runEvidence.ToArray()
        pairs = $pairs }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Último relatório do comparador NerdWow')
    $lines.Add('')
    if ($null -eq $Run) { $lines.Add("Autoteste — nenhuma execução lida · $status") }
    else { $lines.Add("Autoteste $($report.version) · $($report.startedAt) · $status") }
    $lines.Add("Gerado em $($report.generatedAt)")
    if ($Reason) { $lines.Add("Motivo — $Reason") }
    if ($report.progress) { $lines.Add("Etapa — $($report.progress)") }
    if ($checkpointPath) { $lines.Add("Progresso por cena — $checkpointPath") }
    $lines.Add('')
    foreach ($line in $runEvidence) { $lines.Add("- $line") }
    $lines.Add('')
    foreach ($pair in $pairs) {
        $lines.Add("## $($pair.label)")
        $lines.Add('')
        $lines.Add("- Print: $($pair.print) · carimbo do arquivo: $($pair.stamp) · solicitado: $($pair.requestedStamp)")
        $lines.Add("- Condição: $($pair.status) · SSIM $(Format-Number $pair.ssim) · ΔE médio $(Format-Number $pair.deltaE)")
        if ($pair.regions) { $lines.Add("- Regiões (0–100): $($pair.regions)") }
        if ($pair.reason) { $lines.Add("- Motivo: $($pair.reason)") }
        if ($pair.PSObject.Properties['referenceVersion'] -and $pair.referenceVersion) { $lines.Add("- Referência do jogo: $($pair.referenceVersion)") }
        if ($pair.PSObject.Properties['mockup'] -and $pair.mockup) {
            $mockup = $pair.mockup
            if ($mockup.PSObject.Properties['reason']) { $lines.Add("- Distância do mockup: $($mockup.reason)") }
            else {
                $scores = $mockup.regionScores.PSObject.Properties | ForEach-Object { '{0} {1:N1}' -f $_.Name,$_.Value }
                $lines.Add("- Distância do mockup: SSIM $(Format-Number $mockup.ssim) · ΔE médio $(Format-Number $mockup.deltaE) · $($scores -join ' · ')")
            }
        }
        $lines.Add('')
    }
    New-Item -ItemType Directory -Path $ReportDir -Force | Out-Null
    $jsonFile = Join-Path $ReportDir 'ultimo-relatorio.json'
    $markdownFile = Join-Path $ReportDir 'ultimo-relatorio.md'
    $json = ConvertTo-Json -InputObject $report -Depth 8
    $markdown = $lines -join "`n"
    $token = [guid]::NewGuid().ToString('N')
    $jsonTemp = "$jsonFile.$token.tmp"; $markdownTemp = "$markdownFile.$token.tmp"
    try {
        [IO.File]::WriteAllText($jsonTemp, $json, $utf8)
        [IO.File]::WriteAllText($markdownTemp, $markdown, $utf8)
        foreach ($file in @(@($jsonTemp,$jsonFile),@($markdownTemp,$markdownFile))) {
            if ([IO.File]::Exists($file[1])) { [IO.File]::Replace($file[0],$file[1],[NullString]::Value) }
            else { [IO.File]::Move($file[0],$file[1]) }
        }
    } finally {
        foreach ($temp in @($jsonTemp,$markdownTemp)) { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    }
    if ($Quiet) { return }
    $read = if ($null -eq $Run) { 'nenhuma execução' } else { "$($report.version) · $($report.startedAt)" }
    Write-Output "  Execução lida: $read · $status"
    Write-Output "  Último relatório: $markdownFile e $jsonFile (gravado em $((Get-Date).ToString('dd/MM/yyyy HH:mm:ss')))"
}

function Remove-OlderTestShots($Runs, $Latest, [string]$Directory) {
    $latestStart = Get-Field $Latest 'startedAt'
    if ($latestStart -isnot [double] -or $latestStart -le 0) { throw 'Horário da execução mais recente inválido para limpeza.' }
    $protected = @{}
    foreach ($shot in @(Get-List (Get-Field $Latest 'shots'))) {
        $protected[[string](Get-Field $shot 'stamp')] = $true
        $protected[[string](Get-Field $shot 'confirmed')] = $true
    }
    $older = @{}
    foreach ($previous in $Runs) {
        $start = Get-Field $previous 'startedAt'
        $end = Get-Field $previous 'finishedAt'
        if ($start -isnot [double] -or $end -isnot [double] -or $start -ge $latestStart -or $end -ge $latestStart) { continue }
        foreach ($shot in @(Get-List (Get-Field $previous 'shots'))) {
            $stamp = [string](Get-Field $shot 'stamp')
            $at = Get-Field $shot 'at'
            if ($stamp -notmatch '^\d{6}_\d{6}$' -or $protected.ContainsKey($stamp) -or (Get-Field $shot 'outcome') -ne 'ok' -or
                $at -isnot [double] -or $at -lt $start -or $at -gt $end) { continue }
            # stamp é local, at vem de GetServerTime. A tolerância só valida o par de relógios.
            # Só são candidatos os dois carimbos registrados pelo cliente.
            $asked = [datetime]::MinValue
            if ([datetime]::TryParseExact($stamp,'MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::AssumeLocal,[ref]$asked) -and
                [Math]::Abs(([DateTimeOffset]$asked).ToUnixTimeSeconds()-$at) -le 3) {
                $confirmed = [string](Get-Field $shot 'confirmed')
                $keys = @($stamp)
                if ($confirmed -and $confirmed -ne $stamp) {
                    $done = [datetime]::MinValue
                    if (-not [datetime]::TryParseExact($confirmed,'MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture,
                        [Globalization.DateTimeStyles]::AssumeLocal,[ref]$done) -or
                        ($done-$asked).TotalSeconds -notin (1..5) -or $protected.ContainsKey($confirmed)) { continue }
                    $keys += $confirmed
                }
                foreach ($key in $keys) {
                    if ($older.ContainsKey($key)) { $protected[$key] = $true }
                    $older[$key] = $stamp
                }
            }
        }
    }
    $removed = 0
    $bytes = [int64]0
    $failures = New-Object System.Collections.Generic.List[string]
    $references = @{}
    $registrations = [IO.File]::ReadAllText($ApprovedFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    if ($registrations.schemaVersion -ne 1) { throw 'Versão do registro de referências inválida.' }
    foreach ($reference in $registrations.scenes) {
        $references[(Get-VisualReferencePath $ReferenceDir $reference.file)] = $true
    }
    if (Test-Path -LiteralPath $Directory -PathType Container) {
        $root = Get-Item -LiteralPath $Directory
        if ($root.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'A pasta de prints é um ponto de redirecionamento.' }
        $matches = Get-ChildItem -LiteralPath $root.FullName -File | Where-Object {
            $_.Name -match '^WoWScrnShot_(\d{6}_\d{6})\.(jpg|jpeg|tga|png)$' -and $older[$Matches[1]]
        } | Group-Object { $older[$_.BaseName.Substring('WoWScrnShot_'.Length)] }
        foreach ($group in $matches) {
            if ($group.Count -ne 1) { continue }
            $file = $group.Group[0]
            if ($references.ContainsKey($file.FullName) -or $protected.ContainsKey($file.BaseName.Substring('WoWScrnShot_'.Length))) { continue }
            if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            try { Remove-Item -LiteralPath $file.FullName -ErrorAction Stop; $removed++; $bytes += $file.Length }
            catch { $failures.Add("$($file.Name) — $($_.Exception.Message)") }
        }
    }
    Write-Output ('Limpeza de prints: {0} arquivo(s), {1:N2} MB liberados.' -f $removed, ($bytes / 1MB))
    if ($failures.Count) { throw ($failures -join ' | ') }
}

if ([string]::IsNullOrWhiteSpace($CompareReportDir)) { $CompareReportDir = Join-Path $PSScriptRoot 'Compare' }
# 0.59.1: tempos das comparações concluídas nesta máquina (fora do repositório, .gitignore), para o aviso do início e a
# média informada no fim. Guarda as 20 últimas: data, cenas e segundos.
$timingFile = Join-Path $CompareReportDir 'tempos-comparacao.json'
function Read-CompareTimings {
    if (-not [IO.File]::Exists($timingFile)) { return @() }
    try { return @(([IO.File]::ReadAllText($timingFile, [Text.Encoding]::UTF8) | ConvertFrom-Json) | Where-Object { $_ -and $_.scenes -gt 0 }) }
    catch { Write-Output "Aviso: '$timingFile' ilegível ($($_.Exception.Message)); a média recomeça."; return @() }
}
function Format-Duration([double]$Seconds) {
    $span = [TimeSpan]::FromSeconds([Math]::Round($Seconds))
    if ($span.TotalMinutes -ge 1) { return ('{0} min {1:D2} s' -f [int][Math]::Floor($span.TotalMinutes), $span.Seconds) }
    return ('{0:N1} s' -f $Seconds)
}
function Get-CompareAverage {
    $list = @(Read-CompareTimings)
    if ($list.Count -eq 0) { return $null }
    $seconds = ($list | Measure-Object -Property seconds -Sum).Sum
    $scenes = ($list | Measure-Object -Property scenes -Sum).Sum
    return [pscustomobject]@{ perScene = $seconds / $scenes; runs = $list.Count; last = $list[-1] }
}
if (-not $NoCompare -and -not $SomenteCapturas) {
    # 0.59.1: a 0.59.0 ficou em "comparação não concluída · inicialização (0/182)": a janela do leitor foi fechada antes
    # do fim. O aviso vem antes de qualquer leitura.
    $average = Get-CompareAverage
    $estimate = if ($average) { "nesta máquina, em média {0} por cena ({1} leitura(s) medida(s)); a última, {2} para {3} cenas" -f
        (Format-Duration $average.perScene), $average.runs, (Format-Duration $average.last.seconds), $average.last.scenes } else { 'ainda sem medida nesta máquina' }
    Write-Output "AVISO: a comparação visual leva alguns minutos ($estimate)."
    Write-Output '       Não feche esta janela até a linha RESULTADO. Se ela for fechada, a próxima leitura retoma de onde parou.'
}
$runEvidence = New-Object System.Collections.Generic.List[string]
$run = $null
$compareCode = 2
$comparisonDirUsed = ''
$reportReason = 'A leitura ainda não chegou à comparação.'
$missingPairs = New-Object System.Collections.Generic.List[object]
$problems = New-Object System.Collections.Generic.List[string]
try {
# Arquivos -------------------------------------------------------------------------------------
$game = Resolve-NerdWowRetailPath -RetailPath $RetailPath
$retail = $game.Path
Write-Output "Pasta do jogo: $retail (origem: $($game.Source))"
if ([string]::IsNullOrWhiteSpace($SavedVariablesFile)) {
    $accounts = Join-Path $retail 'WTF\Account'
    $found = @(Get-ChildItem -LiteralPath $accounts -Directory -ErrorAction SilentlyContinue |
        Where-Object { [string]::IsNullOrWhiteSpace($Account) -or $_.Name -ieq $Account } |
        ForEach-Object { Join-Path $_.FullName 'SavedVariables\NerdWow.lua' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        ForEach-Object { Get-Item -LiteralPath $_ } | Sort-Object LastWriteTime -Descending)
    if ($found.Count -eq 0) {
        $reportReason = "RELATÓRIO AUSENTE: nenhum WTF\Account\*\SavedVariables\NerdWow.lua em '$retail'."
        Write-Output $reportReason
        exit 2
    }
    if ($found.Count -gt 1) { Write-Output "Aviso: $($found.Count) contas com NerdWow; usando a gravada por último. Escolha outra com -Account." }
    $SavedVariablesFile = $found[0].FullName
}
if ([string]::IsNullOrWhiteSpace($TaintLogFile)) { $TaintLogFile = Join-Path $retail 'Logs\taint.log' }
if ([string]::IsNullOrWhiteSpace($ScreenshotsPath)) { $ScreenshotsPath = Join-Path $retail 'Screenshots' }
if ([string]::IsNullOrWhiteSpace($AddOnTocFile)) { $AddOnTocFile = Join-Path $retail 'Interface\AddOns\NerdWow\NerdWow.toc' }
# Versão do addon instalado (## Version do TOC): observação do sentinela de outra versão é histórico e não reprova.
$installedVersion = $null
if (Test-Path -LiteralPath $AddOnTocFile -PathType Leaf) {
    foreach ($line in [IO.File]::ReadAllLines($AddOnTocFile)) { if ($line -match '^##\s*Version:\s*(\S+)') { $installedVersion = $Matches[1] } }
}

if (-not (Test-Path -LiteralPath $SavedVariablesFile -PathType Leaf)) {
    $reportReason = "RELATÓRIO AUSENTE: '$SavedVariablesFile' não existe."
    Write-Output $reportReason
    exit 2
}
$savedItem = Get-Item -LiteralPath $SavedVariablesFile
$content = [IO.File]::ReadAllText($savedItem.FullName, (New-Object Text.UTF8Encoding($false)))
$limits = @{ Journal=4MB; Diagnostics=1MB; SelfTest=2MB }
if ($savedItem.Length -gt 2MB) { $runEvidence.Add('AVISO — dados salvos acima de 2 MiB') }
if ($savedItem.Length -gt 5MB) { $problems.Add('savedvariables_size — arquivo acima de 5 MiB') }
$roots = [regex]::Matches($content,'(?m)^NerdWow_(\w+)\s*=')
$sizes = foreach ($i in 0..($roots.Count - 1)) {
    if (-not $roots.Count) { break }
    $field = $roots[$i].Groups[1].Value
    $end = if ($i+1 -lt $roots.Count) { $roots[$i+1].Index } else { $content.Length }
    $bytes = [Text.Encoding]::UTF8.GetByteCount($content,$roots[$i].Index,($end-$roots[$i].Index))
    if ($limits.ContainsKey($field) -and $bytes -gt $limits[$field]) { $problems.Add("savedvariables_size — $field excedeu $($limits[$field]) bytes") }
    "$field=$bytes"
}
$sizeLine = "savedvariables_size — $($savedItem.Length) bytes no disco · $($sizes -join ' · ')"
$runEvidence.Add($sizeLine)
Write-Output $runEvidence.ToArray()
Write-Output "SavedVariables: $($savedItem.FullName) (gravado em $($savedItem.LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss')))"
if (@(Get-Process -Name 'Wow', 'WowT', 'WowB' -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Output 'Aviso: o jogo está aberto. O WoW só grava SavedVariables no /reload, logout ou ao sair.'
}
# Relatório ainda não gravado: uma sequência de prints (seis ou mais em até 15 minutos) depois da última
# gravação do SavedVariables é a marca de um autoteste que terminou sem /reload nem saída do personagem.
$unsaved = $null
if (Test-Path -LiteralPath $ScreenshotsPath -PathType Container) {
    $newer = @(Get-ChildItem -LiteralPath $ScreenshotsPath -File -Filter 'WoWScrnShot_*' |
        Where-Object { $_.LastWriteTime -gt $savedItem.LastWriteTime.AddSeconds(5) } | Sort-Object LastWriteTime)
    if ($newer.Count -ge 6 -and ($newer[-1].LastWriteTime - $newer[0].LastWriteTime).TotalMinutes -le 15) {
        $unsaved = "{0} prints de {1} a {2}, depois da última gravação" -f $newer.Count,
            $newer[0].LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss'), $newer[-1].LastWriteTime.ToString('HH:mm:ss')
        Write-Output "RELATÓRIO NÃO GRAVADO: $unsaved. O autoteste mais recente ainda não está no arquivo: ele é gravado sozinho no próximo /reload ou ao sair do personagem (o botão Recarregar é um atalho). Abaixo, o último relatório gravado."
    }
}

# Nomes dos sete temas (Temas.md); o relatório grava a chave.
$themeNames = @{ nerdistorias = 'Nerdistórias'; quelthalas = "Quel'Thalas"; alliance = 'Aliança'; horde = 'Horda'; neutral = 'Neutro'; druid = 'Druida'; hunter = 'Caçador' }
function Format-Theme($Key) {
    if (-not $Key) { return $null }
    if ($themeNames.ContainsKey([string]$Key)) { return $themeNames[[string]$Key] }
    return [string]$Key
}
function Format-Variant($Entry) {
    $text = ''
    $variant = Get-Field $Entry 'variant'
    if ($variant) { $text += " · bolsa $variant" }
    $theme = Get-Field $Entry 'theme'
    if ($theme) { $text += " · tema $(Format-Theme $theme)" }
    return $text
}
try {
    $selfTest = Read-LuaRoot $content 'NerdWow_SelfTest'
    $diagnostics = Read-LuaRoot $content 'NerdWow_Diagnostics'
} catch {
    $reportReason = "RELATÓRIO ILEGÍVEL: $($_.Exception.Message)"
    Write-Output $reportReason
    exit 2
}
# Sentinela passivo (0.20.0): casos observados no jogo real e os que ainda aguardam acontecer.
$sentinelCases = [ordered]@{
    combat_dialog = 'Combate com conversa, missão ou comércio abertos'
    combat_native = 'Nova abertura de conversa, missão ou comércio em combate fica nativa'
    bag_combat = 'Bolsa do NerdWow em combate'
    sync_combat = 'Sincronizar recusado em combate'
    buyback = 'Recompra pelo pergaminho (MERCHANT_BUYBACK)'
    quest_board = 'Missão de cartaz'
    quest_repeated = 'Objetivo repetido aparece uma vez'
    secret_capture = 'Captura em instância com valores secretos'
    sort_bags = 'Organizar (SortBags)'
    corner_window = 'Janela da Blizzard aberta pelos cantos fora de combate'
    corner_combat = 'Janela da Blizzard aberta pelos cantos em combate'
    lfg_action = 'Teleportar ou sair pelo olho do Localizador'
    ntf_talk = 'Notificação real: Conversa'
    ntf_whisper = 'Notificação real: Sussurro'
    ntf_quest = 'Notificação real: Missão aceita'
    ntf_done = 'Notificação real: Missão concluída'
    ntf_explore = 'Notificação real: Local descoberto'
    ntf_loot = 'Notificação real: Item'
    ntf_ach = 'Notificação real: Conquista obtida'
    ntf_invite = 'Notificação real: Convite'
    ntf_order = 'Notificação real: Pedido de criação'
    ntf_level = 'Notificação real: Nível'
    ntf_rep = 'Notificação real: Reputação'
    ntf_action = 'Ação de um cartão de notificação'
    inv_bags = 'Inventário da conta: foto real das bolsas'
    inv_bank = 'Inventário da conta: foto real do banco do personagem'
    inv_warband = 'Inventário da conta: foto real do banco do Bando de Guerra'
    inv_guild = 'Inventário da conta: foto real do banco da guilda'
    guild_read = 'Consultas da leitura guiada da guilda'
    bank_proof = 'Autoteste dos bancos no jogo'
    bank_proof_bank = 'Autoteste do banco do personagem'
    bank_proof_warband = 'Autoteste do Bando de Guerra'
    bank_proof_guild = 'Autoteste do banco da guilda'
}
$sentinelProblems = New-Object System.Collections.Generic.List[string]
# 0.26.1: caso genérico addon_blocked (todo ADDON_ACTION_BLOCKED/FORBIDDEN atribuído ao NerdWow, a qualquer momento).
# Mostrado à parte e com destaque; bloqueio gravado na versão instalada reprova a leitura.
function Write-Blocked($Cases) {
    $case = Get-Field $Cases 'addon_blocked'
    $last = Get-Field $case 'last'
    Write-Output ''
    if ($null -eq $last) { Write-Output 'Bloqueios do NerdWow (ADDON_ACTION_BLOCKED/FORBIDDEN): nenhum registrado.'; return }
    $version = [string](Get-Field $last 'version')
    $current = (-not $installedVersion) -or $version -eq $installedVersion
    $total = Format-Number (Get-Field $case 'failed')
    if ($current) {
        Write-Output ('!!! BLOQUEIO DO NERDWOW NA VERSÃO {0}: {1} registro(s) no total; o último em {2} (cena {3}) !!!' -f $version, $total,
            (Format-Time (Get-Field $last 'at')), (Get-Field $last 'scene'))
        $sentinelProblems.Add("ação bloqueada ou proibida do NerdWow na versão $version")
    } else {
        Write-Output ('Bloqueios do NerdWow: o último foi na versão anterior {0}, em {1}; aguarda a {2} (não reprova). {3} registro(s) no total.' -f $version,
            (Format-Time (Get-Field $last 'at')), $installedVersion, $total)
    }
    foreach ($line in @(Get-List (Get-Field $last 'evidence'))) { Write-Output "  $line" }
}
function Write-Sentinel($Root) {
    $data = Get-Field $Root 'sentinel'
    $cases = Get-Field $data 'cases'
    Write-Blocked $cases
    $seen = 0
    $lines = New-Object System.Collections.Generic.List[string]
    $waiting = New-Object System.Collections.Generic.List[string]
    foreach ($id in $sentinelCases.Keys) {
        $case = Get-Field $cases $id
        $last = Get-Field $case 'last'
        if ($null -eq $last) { $waiting.Add($sentinelCases[$id]); continue }
        $seen++
        $status = [string](Get-Field $last 'status')
        $evidence = @(Get-List (Get-Field $last 'evidence')) -join ' · '
        $shot = Get-Field $last 'shot'
        $lines.Add(("  {0}: {1} em {2} (versão {3}, cena {4}; {5} aprovações, {6} reprovações){7}" -f $sentinelCases[$id],
            $(if ($status -eq 'passed') { 'aprovado' } else { 'REPROVADO' }), (Format-Time (Get-Field $last 'at')), (Get-Field $last 'version'),
            (Get-Field $last 'scene'), (Format-Number (Get-Field $case 'passed')), (Format-Number (Get-Field $case 'failed')),
            $(if ($shot) { " · print WoWScrnShot_$shot" } else { '' })))
        if ($evidence) { $lines.Add("    $evidence") }
        $failure = Get-Field $case 'lastFailure'
        $caseVersion = [string](Get-Field $last 'version')
        if ($installedVersion -and $caseVersion -ne $installedVersion) {
            $lines.Add("    observado na versão anterior $caseVersion; aguarda observação na $installedVersion (não reprova)")
            continue
        }
        if ($status -ne 'passed') { $sentinelProblems.Add("sentinela reprovou: $($sentinelCases[$id])") }
        elseif ($null -ne $failure -and (Get-Field $failure 'version') -eq (Get-Field $last 'version')) {
            $lines.Add(("    reprovação anterior nesta versão em {0}: {1}" -f (Format-Time (Get-Field $failure 'at')), (@(Get-List (Get-Field $failure 'evidence')) -join ' · ')))
            $sentinelProblems.Add("sentinela reprovou antes nesta versão: $($sentinelCases[$id])")
        }
    }
    Write-Output ''
    Write-Output ("Sentinela passivo: {0} de {1} casos observados; {2} aguardando acontecer no jogo." -f $seen, $sentinelCases.Count, $waiting.Count)
    foreach ($line in $lines) { Write-Output $line }
    foreach ($title in $waiting) { Write-Output "  aguardando: $title" }
    $perf = Get-Field $data 'perf'
    if ($null -ne $perf) {
        $events = Get-Field $perf 'events'; $total = Get-Field $perf 'totalMs'
        $average = if ($events -is [double] -and $events -gt 0 -and $total -is [double]) { $total / $events } else { $null }
        Write-Output ("  Custo medido na versão {0}: {1} eventos, {2} ms no total, média {3} ms, máximo {4} ms por evento." -f (Get-Field $perf 'version'),
            (Format-Number $events), (Format-Number $total), $(if ($null -ne $average) { $average.ToString('0.###', [Globalization.CultureInfo]::InvariantCulture) } else { '?' }),
            (Format-Number (Get-Field $perf 'maxMs')))
    }
}

$runs = @(Get-List (Get-Field $selfTest 'runs'))
if ($null -eq $selfTest -or (Get-Field $selfTest 'schemaVersion') -ne 1 -or $runs.Count -eq 0) {
    if ($null -ne $selfTest -and (Get-Field $selfTest 'schemaVersion') -eq 1) { Write-Sentinel $selfTest }
    $reportReason = 'RELATÓRIO AUSENTE: NerdWow_SelfTest sem execução gravada. Rode /nerdwow autoteste e grave com /reload ou ao sair do personagem.'
    Write-Output $reportReason
    exit 2
}

# Autoteste ------------------------------------------------------------------------------------
$run = $runs[0]
# Comparar somente rodadas com amostragem, ignorando provas bancárias intermediárias.
foreach ($sample in @($runs | Where-Object { $null -ne (Get-Field $_ 'perf') } | Select-Object -First 2)) {
    $version = Get-Field $sample 'version'
    $when = Format-Time (Get-Field $sample 'startedAt')
    $modules = Get-Field $sample 'modules'
    $work = Get-Field $sample 'work'
    foreach ($phase in 'preparo','capturas') {
        $cost = @(Get-List (Get-Field $work $phase))
        if ($cost.Count -eq 3 -and $cost[0]) {
            $line = '{0} autoteste · {1} · {2} trechos · média/máximo {3:N1}/{4} µs · soma {5} µs' -f $version,$phase,$cost[0],($cost[1]/$cost[0]),$cost[2],$cost[1]
            $runEvidence.Add($line)
            Write-Output $line
        }
    }
    foreach ($record in @(Get-List (Get-Field $sample 'perf'))) {
        $row = @(Get-List $record)
        if ($row.Count -ne 13) { continue }
        $values = if ($row[3] -ge 0) { '{0:N3}/{1:N3} ms' -f ($row[3]/1000),($row[4]/1000) } else { 'indisponível' }
        $active = @(Get-List (Get-Field (Get-Field $sample 'active') $row[0]))
        if ($active.Count) {
            $inventory = "$version $($row[0]) · OnUpdate e temporizadores no início — $($active -join ', ')"
            $runEvidence.Add($inventory)
            Write-Output $inventory
        }
        $parts = foreach ($item in @(Get-List (Get-Field $modules $row[0]))) {
            $cell = @(Get-List $item)
            if ($cell.Count -eq 5) {
                '{0} · {1} chamadas · média/máx. {2}/{3} µs por chamada · soma {4} µs' -f $cell[0],$cell[1],$cell[2],$cell[3],$cell[4]
            }
            if ($cell.Count -eq 4) { '{0} {1:N3}/{2:N3} ms ({3} chamadas)' -f $cell[0],($cell[2]/1000),($cell[3]/1000),$cell[1] }
        }
        if (-not $parts) { $parts='sem amostras internas' }
        $line = "$version ($when) $($row[0]) média/p95 por quadro — NerdWow $values · $($parts -join ' · ')"
        $runEvidence.Add($line)
        Write-Output $line
    }
}
# 0.55.1: a execução lida e o relatório aparecem logo, e o relatório já passa a ser o desta execução.
Write-Output ("Execução lida: NerdWow {0} · autoteste de {1}" -f (Get-Field $run 'version'), (Format-Time (Get-Field $run 'startedAt')))
Write-Output ("Relatório: {0}" -f (Join-Path $CompareReportDir 'ultimo-relatorio.md'))
Write-LatestComparison $run 2 '' $CompareReportDir @() 'Leitura em andamento: o relatório final é gravado no fim desta leitura. Se esta linha ficou, a leitura foi interrompida antes do fim.' -Quiet
$reportReason = 'A execução gravada não tem prints para comparar.'
$professionBytes=Get-Field $run 'professionBytes'
if ($null -ne $professionBytes) { Write-Output ("Profissões reais: {0} receitas no cache; estimativa de {1} bytes nos SavedVariables." -f (Get-Field $run 'professionRecipes'), $professionBytes) }
$newItemsBytes=Get-Field $run 'newItemsBytes'
if ($null -ne $newItemsBytes) { Write-Output ("Itens novos já vistos: {0} no personagem do teste; {1} bytes na conta nos SavedVariables." -f (Get-Field $run 'newItemsKeys'), $newItemsBytes) }
# 0.57.1: linha do tempo dos itens novos na última entrada no mundo (campo aditivo newItemsTimeline da raiz, gravado pelo
# addon a cada entrada; só contagens). Mostra, em cada momento, quantas casas o jogo marcava como novas, quantas tinham
# GUID e quantas tinham brilho visível nos botões, e quantas sem a regra autorizar.
$timeline = Get-Field $selfTest 'newItemsTimeline'
if ($null -ne $timeline) {
    $kinds = @{ login = 'login'; reload = '/reload'; zona = 'troca de zona' }
    $stageNames = @{ entrada = 'entrada'; bag_update = 'primeiro BAG_UPDATE_DELAYED'; pintura = 'primeira pintura'; '3s' = 'após 3 s'; abertura = 'primeira abertura' }
    $kind = [string](Get-Field $timeline 'kind')
    Write-Output ("Itens novos na última entrada no mundo ({0}, {1}, NerdWow {2}):" -f $(if ($kinds.ContainsKey($kind)) { $kinds[$kind] } else { $kind }),
        (Format-Time (Get-Field $timeline 'at')), (Get-Field $timeline 'version'))
    $stages = @(Get-List (Get-Field $timeline 'stages'))
    if ($stages.Count -eq 0) { Write-Output '  nenhum momento registrado.' }
    foreach ($stage in $stages) {
        $name = [string](Get-Field $stage 's')
        $ms = Get-Field $stage 't'
        $seconds = if ($ms -is [double]) { ($ms / 1000).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture) } else { '?' }
        Write-Output ("  {0} +{1} s: {2} marcados pelo jogo, {3} casas com item ({4} com GUID), {5} esperando GUID, {6} com brilho visível ({7} sem autorização)." -f `
            $(if ($stageNames.ContainsKey($name)) { $stageNames[$name] } else { $name }), $seconds,
            (Format-Number (Get-Field $stage 'game')), (Format-Number (Get-Field $stage 'items')), (Format-Number (Get-Field $stage 'guid')),
            (Format-Number (Get-Field $stage 'wait')), (Format-Number (Get-Field $stage 'lit')), (Format-Number (Get-Field $stage 'unauth')))
        $unauth = Get-Field $stage 'unauth'
        if ($unauth -is [double] -and $unauth -gt 0) { $problems.Add("itens novos: $(Format-Number $unauth) casa(s) com brilho sem autorização em '$name' na última entrada no mundo") }
    }
}
if ($LimparPrintsAntigos) {
    if ($unsaved) { Write-Output 'Limpeza de prints: 0 arquivos, 0 MB liberados. Há uma execução ainda não gravada.' }
    else {
        try { Remove-OlderTestShots $runs $run $ScreenshotsPath }
        catch { $problems.Add("falha na limpeza de prints: $($_.Exception.Message)") }
    }
}
$bankKinds = @{ banco = 'Banco do personagem'; bando = 'Bando de Guerra'; guilda = 'Banco da guilda' }
$seenBankProofs = @{}
foreach ($entry in $runs) {
    $kind = [string](Get-Field $entry 'bankKind')
    if ($bankKinds.ContainsKey($kind) -and -not $seenBankProofs.ContainsKey($kind)) {
        $seenBankProofs[$kind] = $true
        Write-Output ("{0} · {1} · {2}" -f $bankKinds[$kind], (Get-Field $entry 'status'), (Format-Time (Get-Field $entry 'startedAt')))
        foreach ($line in @(Get-List (Get-Field $entry 'bankEvidence'))) { Write-Output "  Banco: $line" }
    }
}
if (-not (Get-Field $run 'bankKind')) {
    foreach ($line in @(Get-List (Get-Field $run 'bankEvidence'))) { Write-Output "Banco: $line" }
    foreach ($line in @(Get-List (Get-Field $run 'notificationEvidence'))) { Write-Output "Notificações: $line" }
}
$status = [string](Get-Field $run 'status')
$counts = Get-Field $run 'counts'
$started = Get-Field $run 'startedAt'
$statusText = @{ passed = 'aprovado'; failed = 'reprovado'; interrupted = 'interrompido'; running = 'sem fim' }[$status]
Write-Output ''
Write-Output ("Autoteste de {0}: {1}{2}" -f (Format-Time $started), $statusText, $(if (Get-Field $run 'reason') { " (motivo: $(Get-Field $run 'reason'))" } else { '' }))
Write-Output ("  NerdWow {0}; cliente {1} build {2}, Interface do cliente {3}, Interface do TOC {4}" -f (Get-Field $run 'version'),
    (Get-Field $run 'clientVersion'), (Get-Field $run 'clientBuild'), (Format-Number (Get-Field $run 'clientInterface')), (Format-Number (Get-Field $run 'tocInterface')))
Write-Output ("  Tela {0}x{1} ({2}); UIParent {3}x{4}, escala {5}" -f (Format-Number (Get-Field $run 'screenWidth')), (Format-Number (Get-Field $run 'screenHeight')),
    (Get-Field $run 'ratio'), (Format-Number (Get-Field $run 'uiWidth')), (Format-Number (Get-Field $run 'uiHeight')), (Format-Number (Get-Field $run 'uiScale')))
# 0.59.2: escala de referência dos prints (uiScale 0,64, Processos/Autoteste.md) e o que o autoteste conseguiu.
$scaleControl = [string](Get-Field $run 'scaleControl')
if ($scaleControl) {
    $scaleText = @{ applied = 'aplicada'; same = 'já era a do jogador' }[$scaleControl]
    if (-not $scaleText) { $scaleText = "NÃO aplicada ($scaleControl): prints marcados 'escala diferente'" }
    $nerdRun = Get-Field $run 'shotInterfaceScale'
    Write-Output ("  Escala da interface do NerdWow nos prints: {0} · referência 80%" -f $(if ($null -ne ($nerdRun -as [double])) { "$([int64][double]$nerdRun)%" } else { 'não registrada (autoteste anterior à 0.59.3)' }))
    Write-Output ("  Escala dos prints: uiScale {0} · referência 0,64 · {1}{2}" -f $(if ($null -ne ((Get-Field $run 'shotScale') -as [double])) { ([double](Get-Field $run 'shotScale')).ToString('0.####', [Globalization.CultureInfo]::InvariantCulture) } else { '?' }), $scaleText,
        $(if (Get-Field $run 'uiScaleRestored') { " · escala do jogador devolvida ($(Get-Field $run 'uiScaleRestored'))" } else { '' }))
    # O canto direito sobe acima da barra de micro menu e bolsas da Blizzard; a altura padrão das janelas da conta vai
    # até ele. Um topo diferente entre execuções muda o canto e as janelas sem mudança no NerdWow.
    $hudBar = Get-Field $run 'hudBar'
    Write-Output ("  Barra de micro menu e bolsas da Blizzard: {0}" -f $(if ($null -ne ($hudBar -as [double])) { "topo a {0} unidades da base (posiciona o canto direito e a altura das janelas da conta)" -f ([double]$hudBar).ToString('0.#', [Globalization.CultureInfo]::InvariantCulture) } else { 'escondida ou não registrada' }))
} else {
    Write-Output '  Escala dos prints: não registrada (autoteste anterior à 0.59.2); o comparador marca os pares "escala diferente".'
}
Write-Output ("  Verificações: {0}; aprovadas {1}; reprovadas {2}; ignoradas {3}" -f (Format-Number (Get-Field $counts 'checks')),
    (Format-Number (Get-Field $counts 'passed')), (Format-Number (Get-Field $counts 'failed')), (Format-Number (Get-Field $counts 'skipped')))
$themes = @(Get-List (Get-Field $run 'themes'))
$performanceRows = @(Get-List (Get-Field $run 'perf'))
if ($performanceRows.Count) {
    $baselineFps = 0
    $performanceTable = foreach ($record in $performanceRows) {
        $cells = @(Get-List $record)
        if ($cells.Count -ne 13) { throw 'Linha inválida na medição de desempenho do autoteste.' }
        $averageFps = $cells[1] / 100
        if ($cells[0] -eq 'base') { $baselineFps = $averageFps }
        [pscustomobject]@{
            Cena = $cells[0]
            'FPS médio/mín.' = '{0:N2}/{1:N2}' -f $averageFps, ($cells[2] / 100)
            'Δ FPS' = if ($baselineFps -gt 0) { '{0:+0.0;-0.0;0.0}%' -f (100 * ($averageFps / $baselineFps - 1)) } else { '—' }
            'CPU média/pico ms' = if ($cells[3] -ge 0) { '{0:N3}/{1:N3}' -f ($cells[3] / 1000), ($cells[4] / 1000) } else { 'indisponível' }
            Quadros = $cells[5]; Regiões = $cells[6]; Texturas = $cells[7]
            'Animações/loops' = '{0}/{1}' -f $cells[8], $cells[9]
            Layouts = $cells[10]; 'Amostras FPS/CPU' = '{0}/{1}' -f $cells[11], $cells[12]
        }
    }
    Write-Output 'Desempenho no cliente (3 s por cena; limites: -15% de FPS médio, 0,2/2 ms de CPU, zero loops):'
    Write-Output (($performanceTable | Format-Table -AutoSize | Out-String -Width 180).TrimEnd())
}
if ($themes.Count -gt 0) {
    Write-Output ("  Temas exercitados ({0}): {1}" -f $themes.Count, (($themes | ForEach-Object { Format-Theme $_ }) -join ', '))
}
if ($status -ne 'passed') { $problems.Add("autoteste $statusText") }
foreach ($failure in @(Get-List (Get-Field $run 'failures'))) {
    $size = Get-Field $failure 'textSize'
    Write-Output ("  REPROVADO: {0}{1} · texto {2} · {3} · {4}{5}" -f (Get-Field $failure 'scene'), (Format-Variant $failure),
        $(if ($null -ne $size) { "$(Format-Number $size)%" } else { '—' }),
        (Get-Field $failure 'check'), $(if (Get-Field $failure 'region') { Get-Field $failure 'region' } else { '—' }),
        $(if (Get-Field $failure 'detail') { " · $(Get-Field $failure 'detail')" } else { '' }))
}
$dropped = Get-Field $run 'failuresDropped'
if ($dropped -is [double] -and $dropped -gt 0) { Write-Output "  (+$(Format-Number $dropped) falhas além do limite gravado)" }
# 0.24.3: notas e temas acima do limite também são contados (nada some em silêncio).
$notesDropped = Get-Field $run 'notesDropped'
if ($notesDropped -is [double] -and $notesDropped -gt 0) { Write-Output "  (+$(Format-Number $notesDropped) notas além do limite gravado)" }
$themesDropped = Get-Field $run 'themesDropped'
if ($themesDropped -is [double] -and $themesDropped -gt 0) { Write-Output "  (+$(Format-Number $themesDropped) temas além do limite gravado)" }
$shotsDropped = Get-Field $run 'shotsDropped'
if ($shotsDropped -is [double] -and $shotsDropped -gt 0) {
    Write-Output "  PRINTS PERDIDOS: $(Format-Number $shotsDropped) print(s) tirados além do limite do relatório"
    $problems.Add("$(Format-Number $shotsDropped) prints sem registro no relatório")
}
# 0.55.1: print não tirado por falta de lugar no relatório (o jogo consulta o lugar antes de cada print).
$shotsRefused = Get-Field $run 'shotsRefused'
if ($shotsRefused -is [double] -and $shotsRefused -gt 0) {
    Write-Output "  PRINTS NÃO TIRADOS: $(Format-Number $shotsRefused) cena(s) sem print porque o relatório estava cheio"
    $problems.Add("$(Format-Number $shotsRefused) prints não tirados (relatório cheio)")
}
foreach ($note in @(Get-List (Get-Field $run 'notes'))) {
    $size = Get-Field $note 'textSize'
    Write-Output ("  ignorado: {0}{1}{2} · {3} · {4}" -f (Get-Field $note 'scene'), (Format-Variant $note),
        $(if ($null -ne $size) { " · texto $(Format-Number $size)%" } else { '' }), (Get-Field $note 'check'), (Get-Field $note 'detail'))
}

# Prints (0.19.0): hora local do pedido no relatório; o arquivo pode sair até 5 s depois.
$shots = @(Get-List (Get-Field $run 'shots'))
$registration = Get-Field $run 'nativeRegistration'
if ($registration) { Write-Output "Reinscrição nativa observada: $registration" }
$expectedShots = Get-Field $run 'shotsExpected'
if ($expectedShots -is [double] -and $expectedShots -eq 0) {
    $problems.Add("Nenhuma captura foi solicitada na rodada visual.")
}
if ($expectedShots -is [double] -and $expectedShots -gt $shots.Count) {
    $problems.Add("Capturas incompletas: $expectedShots previstas e $($shots.Count) registradas. Confira shots_recorded.")
}
if ($shots.Count -gt 0) {
    $shotPattern = '^WoWScrnShot_(?<stamp>\d{6}_\d{6})\.(?:jpg|jpeg|tga|png)$'
    $shotFiles = @()
    if (Test-Path -LiteralPath $ScreenshotsPath -PathType Container) {
        $shotFiles = @(Get-ChildItem -LiteralPath $ScreenshotsPath -File | Where-Object { $_.Name -match $shotPattern } | ForEach-Object {
            $when = [datetime]::MinValue
            $null = $_.Name -match $shotPattern
            if ([datetime]::TryParseExact($Matches.stamp, 'MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::AssumeLocal, [ref]$when)) {
                [pscustomobject]@{ File = $_; Time = $when }
            }
        })
    }
    if ($ListarPrintsSemCarimbo -and $started -is [double]) {
        $known = @{}
        foreach ($previous in $runs) {
            foreach ($shot in @(Get-List (Get-Field $previous 'shots'))) {
                foreach ($key in 'stamp','confirmed') { $known[[string](Get-Field $shot $key)] = $true }
            }
        }
        $cutoff = [DateTimeOffset]::FromUnixTimeSeconds([int64]$started).ToLocalTime().DateTime
        foreach ($item in $shotFiles) {
            $key = $item.Time.ToString('MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture)
            if ($item.Time -lt $cutoff -and -not $known.ContainsKey($key)) {
                Write-Output "Print antigo sem carimbo comprovado, pode ser pessoal — $($item.File.Name)"
            }
        }
    }
    # Uma captura atrasada nunca pode tomar o arquivo exato da cena seguinte.
    $reserved = @{}
    foreach ($request in $shots) {
        $key = [string](Get-Field $request 'stamp')
        if ($key) { $reserved[$key] = $true }
    }
    $used = @{}
    $found = 0
    $lines = New-Object System.Collections.Generic.List[string]
    $pairsInput = New-Object System.Collections.Generic.List[object]
    $sequence=0
    foreach ($shot in $shots) {
        $sequence++
        $nextStamp=if ($sequence -lt $shots.Count) { [string](Get-Field $shots[$sequence] 'stamp') } else { '' }
        $nextTime=[datetime]::MaxValue
        if ($nextStamp -and -not [datetime]::TryParseExact($nextStamp,'MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeLocal,[ref]$nextTime)) { $nextTime=[datetime]::MaxValue }
        $stamp = [string](Get-Field $shot 'stamp')
        $outcome = [string](Get-Field $shot 'outcome')
        $match = $null
        $asked = [datetime]::MinValue
        if ($stamp -and [datetime]::TryParseExact($stamp, 'MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::AssumeLocal, [ref]$asked)) {
            $match = $shotFiles | Where-Object { -not $used.ContainsKey($_.File.FullName) -and ($_.Time - $asked).TotalSeconds -ge 0 -and ($_.Time - $asked).TotalSeconds -le 5 -and
                ($_.Time -eq $asked -or ($_.Time -lt $nextTime -and -not $reserved.ContainsKey($_.Time.ToString('MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture)))) } |
                Sort-Object { ($_.Time - $asked).TotalSeconds } | Select-Object -First 1
        }
        $size = Get-Field $shot 'textSize'
        $label = "{0}{1}{2}" -f (Get-Field $shot 'scene'), (Format-Variant $shot), $(if ($null -ne $size) { " · texto $(Format-Number $size)%" } else { '' })
        if ($null -ne $match) {
            $used[$match.File.FullName] = $true; $found++
            $lines.Add("  $label → $($match.File.Name)")
            $rect = Get-Field $shot 'rect'
            $entry = [ordered]@{ scene = [string](Get-Field $shot 'scene'); theme = [string](Get-Field $shot 'theme'); file = $match.File.FullName; stamp = $stamp }
            if ($SomenteCapturas -and $outcome -eq 'failed') { continue }
            if ($null -ne $size) { $entry.textSize = [int64]$size }
            if ($rect -is [hashtable]) {
                $entry.rect = [ordered]@{ left = [int64](Get-Field $rect 'left'); top = [int64](Get-Field $rect 'top')
                    width = [int64](Get-Field $rect 'width'); height = [int64](Get-Field $rect 'height') }
            }
            # 0.59.2: escala do print (a da execução, ou a do próprio print quando diferiu); o comparador recusa
            # comparar com uma referência de outra escala.
            $shotScale = Get-Field $shot 'uiScale'
            if ($null -eq $shotScale) { $shotScale = Get-Field $run 'shotScale' }
            if ($null -ne ($shotScale -as [double])) { $entry.uiScale = [double]$shotScale }
            # 0.59.3: Escala da interface do NerdWow do print (a da execução, ou a do print quando diferiu).
            $nerdScale = Get-Field $shot 'interfaceScale'
            if ($null -eq $nerdScale) { $nerdScale = Get-Field $run 'shotInterfaceScale' }
            if ($null -ne ($nerdScale -as [double])) { $entry.interfaceScale = [int64][double]$nerdScale }
            if ($entry.scene -ne 'autoteste_bancos') { $pairsInput.Add($entry) }
        } else {
            $why = if ($outcome -eq 'ok') { 'arquivo não encontrado' } elseif ($outcome -eq 'timeout') { 'sem resposta do cliente' } else { 'o cliente recusou o print' }
            $lines.Add("  $label → sem arquivo ($why)")
            $scene = [string](Get-Field $shot 'scene')
            $problems.Add("print obrigatório ausente · $label")
            if ($scene -ne 'autoteste_bancos') {
                $missingPairs.Add([pscustomobject]@{ label=$label; scene=$scene; theme=Get-Field $shot 'theme'; textSize=$size;
                    print=$null; stamp=$null; requestedStamp=$stamp; status='reprovado';
                    reason=$why; metrics=$null; ssim=$null; deltaE=$null; regions=''; regionScores=$null })
            }
        }
    }
    Write-Output ("Prints: {0} de {1} encontrados em '{2}'" -f $found, $shots.Count, $ScreenshotsPath)
    foreach ($line in $lines) { Write-Output $line }
    # 0.24.3: arquivo de print da janela da execução (do início ao fim, + 5 s) sem registro correspondente. A 0.24.2
    # perdeu 9 prints assim (limite de 48 no gravador) sem que nada apontasse.
    $runFrom = if ($started -is [double]) { [DateTimeOffset]::FromUnixTimeSeconds([int64]$started).ToLocalTime().DateTime } else { $null }
    $finished = Get-Field $run 'finishedAt'
    $runTo = if ($finished -is [double]) { [DateTimeOffset]::FromUnixTimeSeconds([int64]$finished).ToLocalTime().DateTime.AddSeconds(5) } else { $null }
    if ($null -ne $runFrom -and $null -ne $runTo) {
        $orphans = @($shotFiles | Where-Object { -not $used.ContainsKey($_.File.FullName) -and $_.Time -ge $runFrom -and $_.Time -le $runTo } | Sort-Object Time)
        if ($orphans.Count -gt 0) {
            Write-Output ("  PRINTS SEM REGISTRO: {0} arquivo(s) da execução sem entrada no relatório ({1})" -f $orphans.Count,
                ((($orphans | Select-Object -First 5 | ForEach-Object { $_.File.Name }) -join ', ') + $(if ($orphans.Count -gt 5) { ', …' } else { '' })))
            $problems.Add("$($orphans.Count) arquivos de print sem registro")
        }
    }
    # Prints × mockup (0.20.0): cada print com par é comparado ao mockup do mesmo estado.
    if ($SomenteCapturas) {
        if ($unsaved) { throw 'Há um autoteste mais recente. Grave com /reload antes de aprovar.' }
        if (-not $CompareOutDir) { throw '-SomenteCapturas requer -CompareOutDir.' }
        New-Item -ItemType Directory -Path $CompareOutDir -Force | Out-Null
        Write-VisualJson (Join-Path $CompareOutDir 'entrada.json') ([ordered]@{
            version=Get-Field $run 'version'; startedAt=Get-Field $run 'startedAt'
            shots=$pairsInput.ToArray()
        })
        $reportReason = 'Leitura dos prints para aprovação.'
        exit 0
    } elseif ($pairsInput.Count -gt 0 -and $NoCompare) {
        $reportReason = 'Comparação dispensada nesta leitura diagnóstica (-NoCompare).'
        $problems.Add('comparação visual obrigatória não executada (-NoCompare)')
    } elseif ($pairsInput.Count -gt 0) {
        $reportReason = 'Comparação em andamento. Em caso de interrupção externa, consulte a última etapa no arquivo de progresso.'
        $compare = Join-Path $PSScriptRoot 'Compare-NerdWowShots.ps1'
        # 0.59.1: pasta estável por execução do autoteste (versão e início), para uma leitura interrompida ser retomada
        # pela seguinte. Antes, cada leitura usava uma pasta nova com a hora.
        if ([string]::IsNullOrWhiteSpace($CompareOutDir)) {
            $runKey = ('{0}-{1}' -f (Get-Field $run 'version'), (Get-Field $run 'startedAt')) -replace '[^0-9A-Za-z.\-]', '_'
            $CompareOutDir = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-compare\' + $runKey)
        }
        New-Item -ItemType Directory -Path $CompareOutDir -Force | Out-Null
        $compareInput = Join-Path $CompareOutDir 'entrada.json'
        $checkpointPath = Join-Path $CompareOutDir 'progresso.json'
        $resume = $false
        if ([IO.File]::Exists($checkpointPath)) {
            $before = [IO.File]::ReadAllText($checkpointPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($before.stage -ne 'concluída') {
                $done = @($before.pairs | Where-Object { $_ }).Count
                if ($done -gt 0) {
                    $resume = $true
                    Write-Output ("AVISO: a leitura anterior desta execução parou em '{0}' (cena {1} de {2}, {3}). Retomando de onde parou." -f
                        $before.stage, $before.index, $before.total, $before.updatedAt)
                } else {
                    Write-Output ("AVISO: a leitura anterior desta execução parou em '{0}' antes da primeira cena ({1}). A comparação recomeça." -f
                        $before.stage, $before.updatedAt)
                }
            }
        }
        if (-not $resume) {
            Write-VisualJson $checkpointPath ([ordered]@{stage='inicialização'; scene=''; index=0; total=$pairsInput.Count
                updatedAt=(Get-Date).ToString('o'); reason=''; pairs=@() })
        }
        $comparisonDirUsed = $CompareOutDir
        Write-LatestComparison $run 2 $CompareOutDir $CompareReportDir ($missingPairs.ToArray()) $reportReason
        $payload = [ordered]@{ screenWidth = [int64](Get-Field $run 'screenWidth'); screenHeight = [int64](Get-Field $run 'screenHeight'); shots = $pairsInput.ToArray() }
        [IO.File]::WriteAllText($compareInput, (ConvertTo-Json $payload -Depth 6), (New-Object Text.UTF8Encoding($false)))
        Write-Output 'Prints × referência aprovada do jogo:'
        $compareArgs = @('-InputFile', $compareInput, '-OutDir', $CompareOutDir, '-ApprovedFile', $ApprovedFile, '-ReferenceDir', $ReferenceDir)
        if ($NoMockupCapture) { $compareArgs += '-NoCapture' }
        if ($resume) { $compareArgs += '-Resume' }
        $lastMessage = ''
        $clock = [Diagnostics.Stopwatch]::StartNew()
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $compare @compareArgs 2>&1 | ForEach-Object {
            $lastMessage = [string]$_
            Write-Output $lastMessage
        }
        $compareCode = $LASTEXITCODE
        $clock.Stop()
        $checkpoint = [IO.File]::ReadAllText($checkpointPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($compareCode -in 0,1 -and $checkpoint.stage -eq 'concluída') {
            $seconds = $clock.Elapsed.TotalSeconds
            if (-not $LimparPrintsAntigos -and -not $unsaved -and (Get-Field $run 'status') -in 'passed','failed' -and
                -not (Get-Field $run 'bankKind')) {
                try { Remove-OlderTestShots $runs $run $ScreenshotsPath }
                catch { $problems.Add("falha na limpeza de prints: $($_.Exception.Message)") }
            }
            if (-not $resume) {
                # Só comparação inteira entra na média (a retomada mede só uma parte).
                $list = @(Read-CompareTimings) + @([ordered]@{ at = (Get-Date).ToString('o'); scenes = $pairsInput.Count; seconds = [Math]::Round($seconds, 1) })
                Write-VisualJson $timingFile @($list | Select-Object -Last 20)
            }
            $average = Get-CompareAverage
            Write-Output ("Tempo da comparação: {0} para {1} cenas{2}{3}." -f (Format-Duration $seconds), $pairsInput.Count,
                $(if ($resume) { ' (retomada: só a parte que faltava)' } else { '' }),
                $(if ($average) { "; média nesta máquina {0} por cena em {1} leitura(s)" -f (Format-Duration $average.perScene), $average.runs } else { '' }))
        }
        if ($compareCode -in 0,1 -and $checkpoint.stage -ne 'concluída') {
            $compareCode = 2
            $lastMessage = 'O comparador encerrou sem concluir as notas desta execução.'
            Write-Output $lastMessage
        }
        $reportReason = $null
        if ($compareCode -eq 1) { $problems.Add('prints divergentes da referência aprovada') }
        elseif ($compareCode -ne 0) {
            $reportReason = "Comparação visual não concluída (código $compareCode). $lastMessage"
            $problems.Add('comparação visual não concluída')
        }
    } elseif ($missingPairs.Count -gt 0) {
        $reportReason = 'Os prints registrados para a comparação não foram encontrados.'
    }
}

# Interface: TOC instalado contra o que o cliente informou.
$tocInterface = $null
if (Test-Path -LiteralPath $AddOnTocFile -PathType Leaf) {
    $line = Get-Content -LiteralPath $AddOnTocFile -Encoding UTF8 | Where-Object { $_ -match '^##\s*Interface:\s*(\d+)' } | Select-Object -First 1
    if ($line -and $line -match '^##\s*Interface:\s*(\d+)') { $tocInterface = [int64]$Matches[1] }
}
$clientInterface = Get-Field $run 'clientInterface'
if ($null -eq $tocInterface) {
    Write-Output "Interface: TOC instalado não encontrado em '$AddOnTocFile'."
} elseif ($clientInterface -is [double]) {
    $ok = [int64]$clientInterface -eq $tocInterface
    Write-Output ("Interface: TOC instalado {0}; cliente {1} → {2}" -f $tocInterface, (Format-Number $clientInterface), $(if ($ok) { 'confere' } else { 'DIVERGE' }))
    if (-not $ok) { $problems.Add('Interface do TOC instalado diverge do cliente') }
} else {
    Write-Output "Interface: TOC instalado $tocInterface; o cliente não informou a Interface nesta execução."
}

# Diagnóstico: erros registrados desde o início do autoteste reprovam; anteriores são histórico.
$entries = @(Get-List (Get-Field $diagnostics 'entries'))
$recent = @(); $older = 0; $probes = 0; $expected = @(); $reportRepairs = @()
foreach ($entry in $entries) {
    $code = [string](Get-Field $entry 'code')
    if ($code -like 'font_test*') { $probes++; continue }
    if ($code -in 'self_test_runs_trimmed', 'organizer_scope_merged') { $reportRepairs += , $entry; continue }
    if ($code -eq 'organizer_category_cursor_returned') { continue }
    $last = Get-Field $entry 'lastTimestamp'
    if (-not ($started -is [double] -and $last -is [double] -and $last -ge $started)) { $older++; continue }
    # Oferta sem ID (iniciada por item): o jogo não informa o ID e o texto é preservado como QUEST_OFFER_UNIDENTIFIED.
    # É degradação prevista pelo contrato da captura, não falha: aparece como aviso e não reprova.
    $entryContext = Get-Field $entry 'context'
    if ($code -eq 'quest_id_unavailable' -and [string](Get-Field $entryContext 'captureType') -eq 'QUEST_OFFER_UNIDENTIFIED') {
        $expected += , $entry; continue
    }
    $recent += , $entry
}
Write-Output ("Diagnóstico: {0} erros desde o autoteste; {1} anteriores; {2} sondagens de fonte" -f $recent.Count, $older, $probes)
foreach ($entry in $reportRepairs) {
    $label = if ((Get-Field $entry 'code') -eq 'organizer_scope_merged') { 'Migração do organizador' } else { 'Retenção do relatório' }
    Write-Output ("  {0} em {1}: {2}" -f $label, (Format-Time (Get-Field $entry 'lastTimestamp')), (Get-Field $entry 'message'))
}
foreach ($entry in $expected) {
    Write-Output ("  AVISO ESPERADO: {0} ×{1} em {2}: oferta de missão sem ID preservada sem inventar ID" -f (Get-Field $entry 'code'),
        (Format-Number (Get-Field $entry 'count')), (Format-Time (Get-Field $entry 'lastTimestamp')))
}
foreach ($entry in $recent) {
    $message = [string](Get-Field $entry 'message')
    if ($message.Length -gt 160) { $message = $message.Substring(0, 160) + '…' }
    Write-Output ("  ERRO: {0}/{1} ×{2} em {3}: {4}" -f (Get-Field $entry 'category'), (Get-Field $entry 'code'), (Format-Number (Get-Field $entry 'count')),
        (Format-Time (Get-Field $entry 'lastTimestamp')), $message)
}
if ($recent.Count -gt 0) { $problems.Add("$($recent.Count) erros no Diagnóstico") }

# Cada cabeçalho inicia um registro. Linhas de pilha só pertencem ao registro da mesma hora.
$taintHeader = '(?i)\b(?:tainted by|taint from|action was blocked|action was forbidden|ADDON_ACTION_(?:BLOCKED|FORBIDDEN))\b'
$taintStamp = '^(?<date>\d{1,2}/\d{1,2})\s+(?<time>\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?)\s+(?<body>.*)$'
function Get-TaintTime([string]$Date, [string]$Time, [datetime]$Written) {
    $stamp = [datetime]::MinValue
    $formats = [string[]]@('yyyy/M/d HH:mm:ss.FFF', 'yyyy/M/d HH:mm:ss')
    if (![datetime]::TryParseExact("$($Written.Year)/$Date $Time", $formats,
            [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$stamp)) { return $null }
    # O log omite o ano. Uma data futura em relação à gravação pertence ao ano anterior.
    if ($stamp -gt $Written.AddMinutes(5)) { $stamp = $stamp.AddYears(-1) }
    return ([DateTimeOffset]$stamp).ToUnixTimeSeconds()
}
function Read-TaintRecords($File) {
    $current = $null
    foreach ($line in Get-Content -LiteralPath $File.FullName -Encoding UTF8) {
        if ($line -match $taintStamp) {
            $date, $time, $body = $Matches.date, $Matches.time, $Matches.body
            $stamp = "$date $time"
            if ($body -match $taintHeader) {
                if ($null -ne $current) { $current }
                $current = [pscustomobject]@{ Stamp = $stamp; Time = Get-TaintTime $date $time $File.LastWriteTime
                    Text = $line; Header = $body; Stack = [Collections.Generic.List[string]]::new() }
            } elseif ($null -ne $current -and $stamp -eq $current.Stamp -and
                $body -match '^(?:Interface[\\/]|@Interface[\\/]|\[C\]|[\w.:]+\(|\*[\w.]+:)') {
                $current.Stack.Add($body)
            } elseif ($null -ne $current) { $current; $current = $null }
        } elseif ($line -match $taintHeader) {
            if ($null -ne $current) { $current }
            $current = [pscustomobject]@{ Stamp = $null; Time = $null; Text = $line; Header = $line
                Stack = [Collections.Generic.List[string]]::new() }
        } elseif ($null -ne $current -and $null -ne $current.Stamp -and
            $line -match '^\s+(?:@?Interface[\\/]|\[C\]|[\w.:]+\(|\*[\w.]+:)') {
            $current.Stack.Add($line.Trim())
        } elseif ($null -ne $current) { $current; $current = $null }
    }
    if ($null -ne $current) { $current }
}

$taintSetting = Get-Field $run 'taintLog'
$setting = if ($taintSetting -is [double]) { "taintLog $(Format-Number $taintSetting) no início" } else { 'taintLog não registrado nesta execução' }
$exitSetting = Get-Field $run 'taintLogAtExit'
if ($exitSetting -is [double]) { $setting += ", $(Format-Number $exitSetting) ao sair da sessão do teste" }
# 0.16.2: o autoteste tenta ligar a CVar por C_CVar.SetCVar e restaura o valor original após a recarga.
$applied = Get-Field $run 'taintLogApplied'
$control = Get-Field $run 'taintLogControl'
$restored = Get-Field $run 'taintLogRestored'
$effective = if ($applied -is [double]) { $applied } else { $taintSetting }
if ($applied -is [double]) { $setting += "; ligado pelo autoteste em $(Format-Number $applied)" }
elseif ($control -is [string] -and $control -like 'refused:*') { $setting += "; o autoteste não conseguiu ligar ($($control.Substring(8)))" }
$restoreText = @{ restored = 'valor original restaurado após a recarga'; kept = 'mantido ligado pela opção do livro'; failed = 'restauração do valor original falhou' }
if ($restored -is [string] -and $restoreText.ContainsKey($restored)) { $setting += "; $($restoreText[$restored])" }
elseif ($applied -is [double]) { $setting += '; restauração pendente até a próxima recarga' }
$passiveHint = if ($control -is [string] -and $control -like 'refused:*') {
    'A API recusou a alteração: use /console taintLog 1 a cada login para a observação passiva.'
} else {
    'Para a observação passiva, ligue "Manter o registro de taint" no capítulo Avançado do livro ou use /console taintLog 1 a cada login.'
}
$dirty = (Get-Field $run 'sessionContaminated') -eq $true
$dirtyStart = Get-Field $run 'taintStartedAt'
$dirtyEnd = Get-Field $run 'taintEndedAt'
$bounded = $dirty -and $dirtyStart -is [double] -and $dirtyEnd -is [double] -and $dirtyStart -ge $started -and $dirtyEnd -ge $dirtyStart
if ($dirty) {
    if ($bounded) {
        Write-Output ("Sessão marcada pelo autoteste: {0} até {1}." -f (Format-Time $dirtyStart), (Format-Time $dirtyEnd))
    } else {
        Write-Output 'Sessão marcada pelo autoteste sem intervalo completo. Nenhum taint será descontado.'
        $problems.Add('intervalo da sessão do autoteste incompleto')
    }
}

$files = @()
if (-not (Test-Path -LiteralPath $TaintLogFile -PathType Leaf)) {
    $warning = if ($effective -is [double] -and $effective -gt 0 -and $exitSetting -is [double] -and $exitSetting -gt 0) {
        "taint_clean — registro ligado durante a rodada. Arquivo ausente. O nível 1 registra bloqueios e o jogo grava periodicamente e ao sair. Sem confirmação externa de limpeza."
    } else { "taint_clean — SEM EVIDÊNCIA no arquivo atual. Não existe taint.log. $passiveHint" }
    $runEvidence.Add($warning)
    Write-Output $warning
}
if (Test-Path -LiteralPath $TaintLogFile -PathType Leaf) { $files += Get-Item -LiteralPath $TaintLogFile }
if (!$PSBoundParameters.ContainsKey('TaintLogFile')) {
    foreach ($suffix in '.old', '.bak') {
        $archive = $TaintLogFile + $suffix
        if (Test-Path -LiteralPath $archive -PathType Leaf) { $files += Get-Item -LiteralPath $archive }
    }
}
$unexpected = [Collections.Generic.List[string]]::new()
$expected = 0
$olderTaint = 0
foreach ($file in $files) {
    $mtime = ([DateTimeOffset]$file.LastWriteTimeUtc).ToUnixTimeSeconds()
    foreach ($record in Read-TaintRecords $file) {
        if ($started -is [double] -and (
            ($null -ne $record.Time -and $record.Time -lt $started) -or
            ($null -eq $record.Time -and $mtime -lt $started))) { $olderTaint++; continue }
        $trace = @($record.Header) + $record.Stack.ToArray()
        $origin = $record.Header -match '(?i)\b(?:tainted by|taint from)\s+NerdWow(?=\s|$)'
        $testStack = $trace -match '(?i)(?:^|\s|@)Interface[\\/]AddOns[\\/]NerdWow[\\/]Integration[\\/]SelfTest\.lua:\d+\s+NerdWowSelfTest(?:Open|Close)NativeBags\('
        $nativeStack = $trace -match '(?i)Interface[\\/].*[\\/]ContainerFrame\.lua:\d+'
        if ($bounded -and $null -ne $record.Time -and $record.Time -ge $dirtyStart -and $record.Time -le $dirtyEnd -and
            $origin -and $testStack -and $nativeStack) { $expected++; continue }
        $unexpected.Add($record.Text)
    }
}
if ($unexpected.Count -gt 0) {
    Write-Output "Taint: REPROVADO ($setting); $($unexpected.Count) registros não atribuídos à abertura de bolsas do autoteste."
    foreach ($line in $unexpected | Select-Object -Last 10) { Write-Output "  TAINT: $line" }
    $problems.Add("$($unexpected.Count) registros inesperados de taint")
} elseif ($effective -isnot [double] -or $effective -eq 0) {
    Write-Output "Taint: SEM EVIDÊNCIA ($setting). $passiveHint"
} elseif ($files.Count -eq 0) {
    Write-Output "Taint: $setting; nenhum taint.log disponível."
} else {
    Write-Output "Taint: $setting; nenhum registro inesperado desde o início nos logs disponíveis."
}
Write-Output "  Taint atribuído ao autoteste: $expected; registros anteriores: $olderTaint."

Write-Sentinel $selfTest
foreach ($item in $sentinelProblems) { $problems.Add($item) }

Write-Output ''
if ($null -ne $unsaved) {
    $reportReason = "Há uma execução mais recente ainda não gravada. $unsaved"
    Write-Output "RESULTADO: RELATÓRIO NÃO GRAVADO — $unsaved. Rode /reload ou saia do personagem e leia de novo."
    exit 2
}
if ($problems.Count -eq 0) {
    if ($compareCode -eq 0 -and @($checkpoint.pairs | Where-Object { $_.status -in 'aguardando aprovação','reaprovar' }).Count) {
        Write-Output 'RESULTADO: AUTOTESTE APROVADO · COMPARAÇÃO VISUAL AGUARDANDO APROVAÇÃO'
    } else { Write-Output 'RESULTADO: APROVADO' }
    exit 0
}
Write-Output ('RESULTADO: REPROVADO — ' + ($problems -join '; '))
exit 1
} catch {
    $compareCode = 2
    $reportReason = "Erro no leitor: $($_.Exception.Message)"
    Write-Output $reportReason
    exit 2
} finally {
    if ($null -ne $problems) {
        $cleanupErrors = @($problems | Where-Object { $_ -like 'falha na limpeza de prints:*' })
        if ($cleanupErrors.Count) { $reportReason = (@($reportReason) + $cleanupErrors | Where-Object { $_ }) -join ' | ' }
    }
    try {
        Write-LatestComparison $run $compareCode $comparisonDirUsed $CompareReportDir ($missingPairs.ToArray()) $reportReason
    } catch {
        $failure = "Falha ao atualizar os relatórios em '$CompareReportDir' — $($_.Exception.Message)"
        Write-Output $failure
        try { Write-LatestComparison $run 2 '' $CompareReportDir ($missingPairs.ToArray()) $failure }
        catch { Write-Output "Falha ao gravar o motivo no relatório — $($_.Exception.Message)" }
        exit 2
    }
}
