[CmdletBinding()]
param()

# Cenários do leitor do autoteste sobre fixtures isoladas em %TEMP%: aprovação, reprovação por
# autoteste/Interface/Diagnóstico/taint, relatório ausente ou ilegível, escolha de conta,
# escapes do literal Lua e nenhuma escrita nos arquivos lidos.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$reader = Join-Path (Split-Path -Parent $PSScriptRoot) 'Read-NerdWowSelfTest.ps1'
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-read-tests-' + [guid]::NewGuid().ToString('N'))
$passed = 0
$started = 1795000000

function Assert([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}
function Write-Fixture([string]$Path, [string]$Content) {
    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}
function Snapshot([string]$Root) {
    return (@(Get-ChildItem -LiteralPath $Root -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        $_.FullName + ':' + $_.LastWriteTimeUtc.Ticks + ':' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    }) -join "`n")
}
function Invoke-Reader([string[]]$Arguments) {
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader @Arguments 2>&1
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = (@($output | ForEach-Object { [string]$_ }) -join "`n") }
}
function Expect([object]$Result, [int]$Code, [string[]]$Patterns) {
    Assert ($Result.Code -eq $Code) "Código esperado $Code, obtido $($Result.Code):`n$($Result.Text)"
    foreach ($pattern in $Patterns) {
        Assert ($Result.Text -match $pattern) "Saída sem '$pattern':`n$($Result.Text)"
    }
    $script:passed++
}

# Evento sem tipo com texto que imita uma raiz: o leitor não pode confundi-lo com NerdWow_SelfTest.
$brokenEvent = @'
{
["payload"] = { ["name"] = "NerdWow_SelfTest = { quebrado" },
}, -- [1]
'@
# SavedVariables no formato que o WoW grava: chaves entre colchetes, `-- [n]` nas listas.
function Saved([string]$Status, [string]$Failures, [string]$Diagnostics, [string]$Extra = '', [string]$Events = $brokenEvent) {
    return @"
NerdWow_Journal = {
["schemaVersion"] = 1,
["events"] = {
$Events
},
}
NerdWow_Settings = {
["schemaVersion"] = 1,
["textSize"] = 100,
}
NerdWow_Diagnostics = {
["schemaVersion"] = 1,
["entries"] = {
$Diagnostics
},
}
NerdWow_SelfTest = {
["schemaVersion"] = 1,
["runs"] = {
{
["status"] = "$Status",
["version"] = "0.15.0",
["clientVersion"] = "12.1.7",
["clientBuild"] = "99999",
["clientInterface"] = 120107,
["tocInterface"] = 120107,
["screenWidth"] = 3440,
["screenHeight"] = 1440,
["ratio"] = "21:9",
["uiWidth"] = 2048.5,
["uiHeight"] = 857.25,
["uiScale"] = 0.71,
["startedAt"] = $started,
["finishedAt"] = $($started + 90),
["counts"] = {
["checks"] = 120,
["passed"] = 117,
["failed"] = 2,
["skipped"] = 1,
},
["failures"] = {
$Failures
},
["notes"] = {
{
["scene"] = "bolsa",
["check"] = "bags_hidden",
["detail"] = "bolsas da Blizzard fechadas no in\195\173cio",
}, -- [1]
},
["failuresDropped"] = 0,
$Extra
}, -- [1]
{
["status"] = "passed",
["counts"] = { ["checks"] = 1, ["passed"] = 1, ["failed"] = 0, ["skipped"] = 0, },
["failures"] = {},
["notes"] = {},
}, -- [2]
},
}
"@
}
$failure = @'
{
["scene"] = "vendedor",
["textSize"] = 140,
["check"] = "overlap",
["region"] = "texto \"D\195\170 uma olhada\" \\ fim",
["detail"] = "sobre texto \"Compras\" (193.1\195\15112.0)",
}, -- [1]
'@
$oldError = @'
{
["category"] = "interface",
["code"] = "show_failed",
["message"] = "antigo",
["count"] = 2,
["timestamp"] = 1700000000,
["lastTimestamp"] = 1700000000,
}, -- [1]
{
["category"] = "interface",
["code"] = "font_test",
["message"] = "sondagem",
["count"] = 1,
["timestamp"] = 1795000100,
["lastTimestamp"] = 1795000100,
}, -- [2]
'@
$newError = @'
{
["category"] = "interface",
["code"] = "self_test_failed",
["message"] = "Integration/SelfTest.lua:42: falha\nlinha 2",
["count"] = 1,
["timestamp"] = 1795000050,
["lastTimestamp"] = 1795000050,
}, -- [3]
'@

try {
    $retail = Join-Path $fixtureRoot '_retail_'
    $account = Join-Path $retail 'WTF\Account\11111111#1\SavedVariables\NerdWow.lua'
    $toc = Join-Path $retail 'Interface\AddOns\NerdWow\NerdWow.toc'
    $taint = Join-Path $retail 'Logs\taint.log'
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n"

    # 1. Aprovado: autoteste passou, TOC confere, só erros antigos e sondagens, sem taint.log.
    Write-Fixture $account (Saved 'passed' '' $oldError)
    $before = Snapshot $retail
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 0 @('RESULTADO: APROVADO', 'Interface: TOC instalado 120107; cliente 120107 → confere',
        'Diagnóstico: 0 erros desde o autoteste; 1 anteriores; 1 sondagens de fonte', 'Taint: sem evidência\. A execução não registrou a CVar taintLog',
        'Vendas registradas no diário depois do autoteste: 0', 'Tela 3440x1440 \(21:9\)',
        'UIParent 2048\.5x857\.25, escala 0\.71', 'ignorado: bolsa · bags_hidden · bolsas da Blizzard fechadas no início',
        'Verificações: 120; aprovadas 117; reprovadas 2; ignoradas 1')
    Assert ((Snapshot $retail) -eq $before) 'O leitor alterou arquivos lidos'
    Assert (@(Get-ChildItem -LiteralPath $fixtureRoot -Recurse -File).Count -eq 2) 'O leitor criou arquivos'
    $passed++

    # 2. Reprovado: falha de geometria com escapes, erro novo no Diagnóstico, taint recente e Interface divergente.
    Write-Fixture $account (Saved 'failed' $failure ($oldError + "`n" + $newError))
    Write-Fixture $toc "## Interface: 120105`n"
    Write-Fixture $taint "12/3 10:00:00.000  Global variable X tainted by NerdWow - Interface/AddOns/NerdWow/Bootstrap.lua:1`n12/3 10:00:01.000  Other addon line`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 60).UtcDateTime
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 1 @('RESULTADO: REPROVADO', 'autoteste reprovado', 'Interface do TOC instalado diverge do cliente', '1 erros no Diagnóstico',
        '1 linhas de taint citando NerdWow', 'REPROVADO: vendedor · texto 140% · overlap · texto "Dê uma olhada" \\ fim · sobre texto "Compras" \(193\.1×12\.0\)',
        'ERRO: interface/self_test_failed ×1', 'TAINT: .*tainted by NerdWow', 'TOC instalado 120105; cliente 120107 → DIVERGE')
    Assert ($result.Text -notmatch 'Other addon line') 'taint.log sem filtro'

    # 3. taint.log antigo é informado, mas não reprova.
    Write-Fixture $account (Saved 'passed' '' $oldError)
    Write-Fixture $toc "## Interface: 120107`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started - 3600).UtcDateTime
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 0 @('1 linhas antigas citam NerdWow, anteriores ao autoteste', 'RESULTADO: APROVADO')

    # 4. Interrompido reprova e mostra o motivo.
    Write-Fixture $account (Saved 'interrupted' '' $oldError '["reason"] = "combat",')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('interrompido \(motivo: combat\)', 'autoteste interrompido')

    # 5. Relatório ausente, raiz sem execução, arquivo ilegível e arquivo inexistente.
    Write-Fixture $account "NerdWow_Journal = {`n}`n"
    Expect (Invoke-Reader @('-RetailPath', $retail)) 2 @('RELATÓRIO AUSENTE: NerdWow_SelfTest sem execução')
    Write-Fixture $account "NerdWow_SelfTest = {`n[`"schemaVersion`"] = 1,`n[`"runs`"] = {`n},`n}`n"
    Expect (Invoke-Reader @('-RetailPath', $retail)) 2 @('sem execução gravada')
    Write-Fixture $account "NerdWow_SelfTest = {`n[`"schemaVersion`"] = 1,`n[`"runs`"] = { os.exit(3) },`n}`n"
    Expect (Invoke-Reader @('-RetailPath', $retail)) 2 @('RELATÓRIO ILEGÍVEL')
    Expect (Invoke-Reader @('-SavedVariablesFile', (Join-Path $fixtureRoot 'nada.lua'), '-RetailPath', $retail)) 2 @("RELATÓRIO AUSENTE: '.*nada\.lua' não existe")
    Expect (Invoke-Reader @('-RetailPath', (Join-Path $fixtureRoot 'vazio'))) 2 @('nenhum WTF')

    # 6. Duas contas: usa a gravada por último e avisa; -Account escolhe a outra.
    Write-Fixture $account (Saved 'passed' '' $oldError)
    $second = Join-Path $retail 'WTF\Account\22222222#1\SavedVariables\NerdWow.lua'
    Write-Fixture $second (Saved 'failed' $failure $oldError)
    (Get-Item -LiteralPath $account).LastWriteTimeUtc = [DateTime]::UtcNow.AddHours(-2)
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('Aviso: 2 contas', '22222222#1')
    Expect (Invoke-Reader @('-RetailPath', $retail, '-Account', '11111111#1')) 0 @('11111111#1', 'RESULTADO: APROVADO')

    # 7. taintLog: desligado (sem evidência), ligado sem arquivo, ligado com arquivo recente sem NerdWow e ligado com NerdWow.
    Remove-Item -LiteralPath $second -Force
    Remove-Item -LiteralPath $taint -Force
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: SEM EVIDÊNCIA\. taintLog estava desligado', 'RESULTADO: APROVADO')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: taintLog 1 no início; nenhum taint\.log gravado: nenhuma ação bloqueada registrada')
    Write-Fixture $taint "12/3 10:00:01.000  Other addon line`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 60).UtcDateTime
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: taintLog 1 no início; taint\.log de .* sem linhas do NerdWow')
    Write-Fixture $taint "12/3 10:00:00.000  Global variable X tainted by NerdWow`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 60).UtcDateTime
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('Taint: REPROVADO \(taintLog 1 no início\); 1 linhas citam NerdWow', '1 linhas de taint citando NerdWow')
    Remove-Item -LiteralPath $taint -Force

    # 8. Modo bolsas, variante nas falhas e notas, e vendas do diário depois do autoteste, sem chave do personagem.
    $variantFailure = @'
{
["scene"] = "vendedor",
["variant"] = "desligada",
["textSize"] = 100,
["check"] = "bags_clear",
["detail"] = "ContainerFrameCombinedBags (3.8\195\151238.0)",
}, -- [1]
'@
    $sales = @"
{
["characterKey"] = "Player-1-ABCDEF",
["id"] = "Player-1-ABCDEF:1",
["sequence"] = 1,
["timestamp"] = $($started - 10),
["type"] = "MERCHANT_SALE",
["payload"] = { ["item"] = { ["itemID"] = 1, ["name"] = "Antes" }, ["quantity"] = 1, ["value"] = { ["money"] = 5 }, ["method"] = "item" },
}, -- [1]
{
["characterKey"] = "Player-1-ABCDEF",
["id"] = "Player-1-ABCDEF:2",
["sequence"] = 2,
["timestamp"] = $($started + 120),
["type"] = "MERCHANT_SALE",
["payload"] = { ["item"] = { ["itemID"] = 2589, ["name"] = "Linho" }, ["quantity"] = 20, ["value"] = { ["money"] = 12345 }, ["method"] = "item",
["npc"] = { ["name"] = "Brabo Tran\195\167amar", ["creatureID"] = 1257, ["source"] = "npc" } },
}, -- [2]
{
["characterKey"] = "Player-1-ABCDEF",
["id"] = "Player-1-ABCDEF:3",
["sequence"] = 3,
["timestamp"] = $($started + 130),
["type"] = "MERCHANT_SALE",
["payload"] = { ["item"] = { ["itemID"] = 3300, ["name"] = "Osso" }, ["quantity"] = 5, ["value"] = { ["money"] = 175 }, ["method"] = "junk",
["npc"] = { ["name"] = "Outro Jogador" } },
}, -- [3]
{
["characterKey"] = "Player-1-ABCDEF",
["id"] = "Player-1-ABCDEF:4",
["sequence"] = 4,
["timestamp"] = $($started + 140),
["type"] = "MERCHANT_PURCHASE",
["payload"] = { ["item"] = { ["itemID"] = 4, ["name"] = "Compra" } },
}, -- [4]
"@
    Write-Fixture $toc "## Interface: 120107`n## Version: 0.15.4`n"
    Write-Fixture $account (Saved 'failed' $variantFailure $oldError '["mode"] = "bolsas", ["taintLog"] = 1,' $sales)
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 1 @('Modo: bolsas', 'REPROVADO: vendedor · bolsa desligada · texto 100% · bags_clear',
        'Vendas registradas no diário depois do autoteste: 2 \(versão do autoteste 0\.15\.0; TOC instalado 0\.15\.4\)',
        'VENDA: .* · Linho ×20 · 1 o 23 p 45 c · clique na bolsa · vendedor Brabo Trançamar',
        'VENDA: .* · Osso ×5 · 0 o 1 p 75 c · vender lixo')
    Assert ($result.Text -notmatch 'Player-1-ABCDEF') 'O leitor mostrou a chave do personagem'
    Assert ($result.Text -notmatch 'Outro Jogador') 'O leitor mostrou um nome sem creatureID de NPC'
    Assert ($result.Text -notmatch 'Antes|Compra') 'O leitor mostrou venda anterior ou outro tipo de evento'

    Write-Output "$passed cenários do leitor do autoteste aprovados; arquivos lidos preservados nas fixtures."
} finally {
    $absoluteFixture = [IO.Path]::GetFullPath($fixtureRoot)
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if (-not $absoluteFixture.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or
        (Split-Path -Leaf $absoluteFixture) -notmatch '^NerdWow-read-tests-[a-f0-9]{32}$') {
        throw 'Limpeza fora da fixture recusada'
    }
    if (Test-Path -LiteralPath $absoluteFixture) { Remove-Item -LiteralPath $absoluteFixture -Recurse -Force }
}
