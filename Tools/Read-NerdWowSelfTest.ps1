[CmdletBinding()]
param(
    [string]$RetailPath = 'E:\Jogos\World of Warcraft\_retail_',
    [string]$Account,
    [string]$SavedVariablesFile,
    [string]$TaintLogFile,
    [string]$AddOnTocFile,
    [string]$ScreenshotsPath
)

# Lê o resultado de /nerdwow autoteste depois de /reload ou logout. Só lê arquivos: não abre o
# jogo, não envia teclas, não toca na memória do processo e não grava nada. O arquivo de
# SavedVariables é interpretado como literal Lua (tabelas, textos, números, booleanos); nada
# dele é executado.
# Prints: cada cena da última execução é ligada ao arquivo WoWScrnShot_<MMDDYY_HHMMSS> que o cliente
# gravou em Screenshots (o arquivo não é apagado, renomeado nem copiado). Prints não mudam o resultado.
# Saída: 0 aprovado, 1 reprovado, 2 relatório ausente ou ilegível.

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

# Arquivos -------------------------------------------------------------------------------------
$retail = [IO.Path]::GetFullPath($RetailPath)
if ([string]::IsNullOrWhiteSpace($SavedVariablesFile)) {
    $accounts = Join-Path $retail 'WTF\Account'
    $found = @(Get-ChildItem -LiteralPath $accounts -Directory -ErrorAction SilentlyContinue |
        Where-Object { [string]::IsNullOrWhiteSpace($Account) -or $_.Name -ieq $Account } |
        ForEach-Object { Join-Path $_.FullName 'SavedVariables\NerdWow.lua' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } |
        ForEach-Object { Get-Item -LiteralPath $_ } | Sort-Object LastWriteTime -Descending)
    if ($found.Count -eq 0) {
        Write-Output "RELATÓRIO AUSENTE: nenhum WTF\Account\*\SavedVariables\NerdWow.lua em '$retail'."
        exit 2
    }
    if ($found.Count -gt 1) { Write-Output "Aviso: $($found.Count) contas com NerdWow; usando a gravada por último. Escolha outra com -Account." }
    $SavedVariablesFile = $found[0].FullName
}
if ([string]::IsNullOrWhiteSpace($TaintLogFile)) { $TaintLogFile = Join-Path $retail 'Logs\taint.log' }
if ([string]::IsNullOrWhiteSpace($ScreenshotsPath)) { $ScreenshotsPath = Join-Path $retail 'Screenshots' }
if ([string]::IsNullOrWhiteSpace($AddOnTocFile)) { $AddOnTocFile = Join-Path $retail 'Interface\AddOns\NerdWow\NerdWow.toc' }

if (-not (Test-Path -LiteralPath $SavedVariablesFile -PathType Leaf)) {
    Write-Output "RELATÓRIO AUSENTE: '$SavedVariablesFile' não existe."
    exit 2
}
$savedItem = Get-Item -LiteralPath $SavedVariablesFile
$content = [IO.File]::ReadAllText($savedItem.FullName, (New-Object Text.UTF8Encoding($false)))
Write-Output "SavedVariables: $($savedItem.FullName) (gravado em $($savedItem.LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss')))"
if (@(Get-Process -Name 'Wow', 'WowT', 'WowB' -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Output 'Aviso: o jogo está aberto. O WoW só grava SavedVariables no /reload, logout ou ao sair.'
}

# Nomes dos seis temas (Temas.md); o relatório grava a chave.
$themeNames = @{ quelthalas = "Quel'Thalas"; alliance = 'Aliança'; horde = 'Horda'; neutral = 'Neutro'; druid = 'Druida'; hunter = 'Caçador' }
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
    Write-Output "RELATÓRIO ILEGÍVEL: $($_.Exception.Message)"
    exit 2
}
$runs = @(Get-List (Get-Field $selfTest 'runs'))
if ($null -eq $selfTest -or (Get-Field $selfTest 'schemaVersion') -ne 1 -or $runs.Count -eq 0) {
    Write-Output 'RELATÓRIO AUSENTE: NerdWow_SelfTest sem execução gravada. Rode /nerdwow autoteste e clique em Recarregar.'
    exit 2
}

# Autoteste ------------------------------------------------------------------------------------
$problems = New-Object System.Collections.Generic.List[string]
$run = $runs[0]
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
Write-Output ("  Verificações: {0}; aprovadas {1}; reprovadas {2}; ignoradas {3}" -f (Format-Number (Get-Field $counts 'checks')),
    (Format-Number (Get-Field $counts 'passed')), (Format-Number (Get-Field $counts 'failed')), (Format-Number (Get-Field $counts 'skipped')))
$themes = @(Get-List (Get-Field $run 'themes'))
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
foreach ($note in @(Get-List (Get-Field $run 'notes'))) {
    $size = Get-Field $note 'textSize'
    Write-Output ("  ignorado: {0}{1}{2} · {3} · {4}" -f (Get-Field $note 'scene'), (Format-Variant $note),
        $(if ($null -ne $size) { " · texto $(Format-Number $size)%" } else { '' }), (Get-Field $note 'check'), (Get-Field $note 'detail'))
}

# Prints (0.19.0): hora local do pedido no relatório; o arquivo pode sair até 5 s depois.
$shots = @(Get-List (Get-Field $run 'shots'))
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
    $used = @{}
    $found = 0
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($shot in $shots) {
        $stamp = [string](Get-Field $shot 'stamp')
        $outcome = [string](Get-Field $shot 'outcome')
        $match = $null
        $asked = [datetime]::MinValue
        if ($stamp -and [datetime]::TryParseExact($stamp, 'MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::AssumeLocal, [ref]$asked)) {
            $match = $shotFiles | Where-Object { -not $used.ContainsKey($_.File.FullName) -and ($_.Time - $asked).TotalSeconds -ge 0 -and ($_.Time - $asked).TotalSeconds -le 5 } |
                Sort-Object { ($_.Time - $asked).TotalSeconds } | Select-Object -First 1
        }
        $size = Get-Field $shot 'textSize'
        $label = "{0}{1}{2}" -f (Get-Field $shot 'scene'), (Format-Variant $shot), $(if ($null -ne $size) { " · texto $(Format-Number $size)%" } else { '' })
        if ($null -ne $match) {
            $used[$match.File.FullName] = $true; $found++
            $lines.Add("  $label → $($match.File.Name)")
        } else {
            $why = if ($outcome -eq 'ok') { 'arquivo não encontrado' } elseif ($outcome -eq 'timeout') { 'sem resposta do cliente' } else { 'o cliente recusou o print' }
            $lines.Add("  $label → sem arquivo ($why)")
        }
    }
    Write-Output ("Prints: {0} de {1} encontrados em '{2}'" -f $found, $shots.Count, $ScreenshotsPath)
    foreach ($line in $lines) { Write-Output $line }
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
$recent = @(); $older = 0; $probes = 0
foreach ($entry in $entries) {
    $code = [string](Get-Field $entry 'code')
    if ($code -like 'font_test*') { $probes++; continue }
    $last = Get-Field $entry 'lastTimestamp'
    if ($started -is [double] -and $last -is [double] -and $last -ge $started) { $recent += , $entry } else { $older++ }
}
Write-Output ("Diagnóstico: {0} erros desde o autoteste; {1} anteriores; {2} sondagens de fonte" -f $recent.Count, $older, $probes)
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

Write-Output ''
if ($problems.Count -eq 0) {
    Write-Output 'RESULTADO: APROVADO'
    exit 0
}
Write-Output ('RESULTADO: REPROVADO — ' + ($problems -join '; '))
exit 1
