[CmdletBinding()]
param(
    [string]$RetailPath = 'E:\Jogos\World of Warcraft\_retail_',
    [string]$Account,
    [string]$SavedVariablesFile,
    [string]$TaintLogFile,
    [string]$AddOnTocFile
)

# Lê o resultado de /nerdwow autoteste depois de /reload ou logout. Só lê arquivos: não abre o
# jogo, não envia teclas, não toca na memória do processo e não grava nada. O arquivo de
# SavedVariables é interpretado como literal Lua (tabelas, textos, números, booleanos); nada
# dele é executado.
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

function Format-Variant($Entry) {
    $variant = Get-Field $Entry 'variant'
    if ($variant) { return " · bolsa $variant" }
    return ''
}
function Format-Money($Copper) {
    if ($Copper -isnot [double]) { return '?' }
    $value = [int64]$Copper
    return ('{0} o {1} p {2} c' -f [math]::Floor($value / 10000), ([math]::Floor($value / 100) % 100), ($value % 100))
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
    Write-Output 'RELATÓRIO AUSENTE: NerdWow_SelfTest sem execução gravada. Rode /nerdwow autoteste, espere o fim e use /reload.'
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
if ((Get-Field $run 'mode') -eq 'bolsas') { Write-Output '  Modo: bolsas (comércio com as bolsas da Blizzard abertas pelo jogador)' }
Write-Output ("  Verificações: {0}; aprovadas {1}; reprovadas {2}; ignoradas {3}" -f (Format-Number (Get-Field $counts 'checks')),
    (Format-Number (Get-Field $counts 'passed')), (Format-Number (Get-Field $counts 'failed')), (Format-Number (Get-Field $counts 'skipped')))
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

# Taint: o autoteste grava a CVar taintLog lida no início (0 desligado; 1 ou mais registra ações
# bloqueadas e o taint que levou a elas). O cliente grava Logs\taint.log periodicamente e no logout
# (warcraft.wiki.gg, CVar taintLog). Três situações: desligado (sem evidência), ligado sem linhas
# do NerdWow depois do início (nada registrado) e ligado com linhas do NerdWow (reprovado).
$taintSetting = Get-Field $run 'taintLog'
$lines = @(); $fresh = $false; $taintItem = $null
if (Test-Path -LiteralPath $TaintLogFile -PathType Leaf) {
    $taintItem = Get-Item -LiteralPath $TaintLogFile
    $lines = @(Get-Content -LiteralPath $TaintLogFile -Encoding UTF8 | Where-Object { $_ -match 'NerdWow' })
    $fresh = $started -is [double] -and $taintItem.LastWriteTime.ToUniversalTime() -ge [DateTimeOffset]::FromUnixTimeSeconds([int64]$started).UtcDateTime
}
$setting = if ($taintSetting -is [double]) { "taintLog $(Format-Number $taintSetting) no início" } else { 'taintLog não registrado nesta execução' }
if ($lines.Count -gt 0 -and $fresh) {
    Write-Output ("Taint: REPROVADO ({0}); {1} linhas citam NerdWow no taint.log de {2}" -f $setting, $lines.Count, $taintItem.LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss'))
    foreach ($line in $lines | Select-Object -Last 10) { Write-Output "  TAINT: $line" }
    $problems.Add("$($lines.Count) linhas de taint citando NerdWow")
} elseif ($taintSetting -isnot [double]) {
    Write-Output 'Taint: sem evidência. A execução não registrou a CVar taintLog (relatório anterior à 0.15.4 ou CVar ilegível).'
} elseif ($taintSetting -eq 0) {
    Write-Output 'Taint: SEM EVIDÊNCIA. taintLog estava desligado no início do autoteste. Digite /console taintLog 1 antes do autoteste e do roteiro manual.'
} elseif ($null -eq $taintItem) {
    Write-Output "Taint: $setting; nenhum taint.log gravado: nenhuma ação bloqueada registrada. O cliente grava o arquivo periodicamente e no logout: leia depois de /reload ou de sair."
} elseif (-not $fresh) {
    Write-Output ("Taint: {0}; taint.log de {1}, anterior ao autoteste: nenhuma ação bloqueada registrada desde o início." -f $setting, $taintItem.LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss'))
} else {
    Write-Output ("Taint: {0}; taint.log de {1} sem linhas do NerdWow: nenhuma ação bloqueada pelo NerdWow registrada." -f $setting, $taintItem.LastWriteTime.ToString('dd/MM/yyyy HH:mm:ss'))
}
if ($lines.Count -gt 0 -and -not $fresh) { Write-Output "  ($($lines.Count) linhas antigas citam NerdWow, anteriores ao autoteste)" }

# Vendas manuais: eventos MERCHANT_SALE do diário depois do início do autoteste, só leitura. Mostra
# hora, item, quantidade, valor, forma e o NPC vendedor; nunca a chave do personagem nem nomes de
# jogadores. O diário não grava versão por evento: a versão mostrada é a do autoteste e a do TOC.
$installedVersion = $null
if (Test-Path -LiteralPath $AddOnTocFile -PathType Leaf) {
    $versionLine = Get-Content -LiteralPath $AddOnTocFile -Encoding UTF8 | Where-Object { $_ -match '^##\s*Version:\s*(\S+)' } | Select-Object -First 1
    if ($versionLine -and $versionLine -match '^##\s*Version:\s*(\S+)') { $installedVersion = $Matches[1] }
}
try { $journal = Read-LuaRoot $content 'NerdWow_Journal' } catch { $journal = $null; Write-Output "Vendas: diário ilegível ($($_.Exception.Message))." }
if ($null -ne $journal) {
    $sales = @(Get-List (Get-Field $journal 'events') | Where-Object {
        (Get-Field $_ 'type') -eq 'MERCHANT_SALE' -and $started -is [double] -and (Get-Field $_ 'timestamp') -is [double] -and (Get-Field $_ 'timestamp') -ge $started })
    Write-Output ("Vendas registradas no diário depois do autoteste: {0} (versão do autoteste {1}; TOC instalado {2})" -f $sales.Count,
        (Get-Field $run 'version'), $(if ($installedVersion) { $installedVersion } else { '?' }))
    foreach ($sale in $sales | Select-Object -Last 10) {
        $payload = Get-Field $sale 'payload'
        $item = Get-Field $payload 'item'; $npc = Get-Field $payload 'npc'
        Write-Output ("  VENDA: {0} · {1} ×{2} · {3} · {4}{5}" -f (Format-Time (Get-Field $sale 'timestamp')), (Get-Field $item 'name'),
            (Format-Number (Get-Field $payload 'quantity')), (Format-Money (Get-Field (Get-Field $payload 'value') 'money')),
            $(if ((Get-Field $payload 'method') -eq 'junk') { 'vender lixo' } else { 'clique na bolsa' }),
            $(if ((Get-Field $npc 'creatureID') -is [double] -and (Get-Field $npc 'name')) { " · vendedor $(Get-Field $npc 'name')" } else { '' }))
    }
    if ($sales.Count -eq 0) { Write-Output '  Nenhuma venda depois do autoteste. Venda um item no roteiro manual e saia com /reload.' }
}

Write-Output ''
if ($problems.Count -eq 0) {
    Write-Output 'RESULTADO: APROVADO'
    exit 0
}
Write-Output ('RESULTADO: REPROVADO — ' + ($problems -join '; '))
exit 1
