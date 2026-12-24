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
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader @Arguments -CompareReportDir (Join-Path $fixtureRoot 'relatorios') 2>&1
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
function Saved([string]$Status, [string]$Failures, [string]$Diagnostics, [string]$Extra = '', [string]$Events = $brokenEvent, [string]$RootExtra = '') {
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
$RootExtra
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

function Stamp([int]$Offset) {
    return [DateTimeOffset]::FromUnixTimeSeconds($started + $Offset).ToLocalTime().ToString('M/d HH:mm:ss.fff', [Globalization.CultureInfo]::InvariantCulture)
}
function Write-Taint([string]$File, [string]$Log) {
    Write-Fixture $File $Log
    (Get-Item -LiteralPath $File).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 180).UtcDateTime
}

try {
    $retail = Join-Path $fixtureRoot '_retail_'
    $account = Join-Path $retail 'WTF\Account\11111111#1\SavedVariables\NerdWow.lua'
    $toc = Join-Path $retail 'Interface\AddOns\NerdWow\NerdWow.toc'
    $taint = Join-Path $retail 'Logs\taint.log'
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n"

    # 1. Aprovado: autoteste passou, TOC confere, só erros antigos e sondagens, sem taint.log.
    $performance = @'
["active"] = { ["mapa"] = { "MinimapFrame.OnUpdate" } },
["work"] = { ["capturas"] = {5, 100, 50} },
["modules"] = { ["mapa"] = { {"acoes", 5, 21, 95}, {"ActionBars.OnEvent.TEST", 2, 4, 7, 8} }, },
["perf"] = {
    {"base", 10000, 9500, -1, -1, 0, 0, 0, 0, 0, 0, 300, 0},
    {"mapa", 9000, 8900, 125, 950, 40, 200, 180, 0, 0, 1, 270, 270},
},
'@
    Write-Fixture $account (Saved 'passed' '' $oldError $performance)
    $before = Snapshot $retail
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 0 @('MinimapFrame.OnUpdate','ActionBars.OnEvent.TEST · 2 chamadas · média/máx. 4/7 µs','capturas · 5 trechos','acoes 0[.,]021/0[.,]095 ms', 'savedvariables_size', 'taint_clean — SEM EVIDÊNCIA','RESULTADO: APROVADO', 'Interface: TOC instalado 120107; cliente 120107 → confere',
        'Diagnóstico: 0 erros desde o autoteste; 1 anteriores; 1 sondagens de fonte', 'Taint: SEM EVIDÊNCIA.*taintLog não registrado',
        'Tela 3440x1440 \(21:9\)',
        'UIParent 2048\.5x857\.25, escala 0\.71', 'ignorado: bolsa · bags_hidden · bolsas da Blizzard fechadas no início',
        'Verificações: 120; aprovadas 117; reprovadas 2; ignoradas 1', 'Desempenho no cliente',
        'base\s+100[.,]00/95[.,]00\s+0[.,]0%\s+indisponível', 'mapa\s+90[.,]00/89[.,]00\s+-10[.,]0%\s+0[.,]125/0[.,]950')
    Assert ((Snapshot $retail) -eq $before) 'O leitor alterou arquivos lidos'
    Assert (@(Get-ChildItem -LiteralPath $fixtureRoot -Recurse -File).Count -eq 4) 'O leitor deve criar apenas os dois relatórios'
    $reportPath = Join-Path $fixtureRoot 'relatorios\ultimo-relatorio.json'
    $firstReport = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($firstReport.version -eq '0.15.0' -and $firstReport.reason -match 'não tem prints') 'Execução sem prints não atualizou o relatório'
    $passed++

    $large = (Saved 'passed' '' $oldError '["taintLog"] = 1, ["taintLogAtExit"] = 1,') + "`nNerdWow_Inventory = { `"" + ('a' * 5MB) + "`" }"
    Write-Fixture $account $large
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare')) 1 @('acima de 2 MiB','arquivo acima de 5 MiB','taint_clean — registro ligado')
    $trimNotice = @"
{ ["category"] = "interface", ["code"] = "self_test_runs_trimmed", ["message"] = "Execuções antigas aparadas do relatório do autoteste: 2.", ["count"] = 1, ["lastTimestamp"] = $started, },
"@
    Write-Fixture $account (Saved 'passed' '' ($oldError + "`n" + $trimNotice))
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Retenção do relatório em .*Execuções antigas aparadas do relatório do autoteste: 2',
        'Diagnóstico: 0 erros desde o autoteste', 'RESULTADO: APROVADO')

    # 2. Reprovado: falha de geometria com escapes, erro novo no Diagnóstico, taint recente e Interface divergente.
    Write-Fixture $account (Saved 'failed' $failure ($oldError + "`n" + $newError))
    Write-Fixture $toc "## Interface: 120105`n"
    Write-Fixture $taint "$(Stamp 20)  Global variable X tainted by NerdWow - Interface/AddOns/NerdWow/Bootstrap.lua:1`n$(Stamp 21)  Other addon line`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 60).UtcDateTime
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 1 @('RESULTADO: REPROVADO', 'autoteste reprovado', 'Interface do TOC instalado diverge do cliente', '1 erros no Diagnóstico',
        '1 registros inesperados de taint', 'REPROVADO: vendedor · texto 140% · overlap · texto "Dê uma olhada" \\ fim · sobre texto "Compras" \(193\.1×12\.0\)',
        'ERRO: interface/self_test_failed ×1', 'TAINT: .*tainted by NerdWow', 'TOC instalado 120105; cliente 120107 → DIVERGE')
    Assert ($result.Text -notmatch 'Other addon line') 'taint.log sem filtro'

    # 3. taint.log antigo é informado, mas não reprova.
    Write-Fixture $account (Saved 'passed' '' $oldError)
    Write-Fixture $toc "## Interface: 120107`n"
    Write-Fixture $taint "$(Stamp -10)  Global variable X tainted by NerdWow`n"
    (Get-Item -LiteralPath $taint).LastWriteTimeUtc = [DateTimeOffset]::FromUnixTimeSeconds($started + 60).UtcDateTime
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 0 @('registros anteriores: 1', 'RESULTADO: APROVADO')

    # 3b. Oferta de missão sem ID (iniciada por item) é aviso esperado: aparece, mas não reprova.
    #     O mesmo código com outro tipo de captura continua sendo erro.
    $notice = $newError.Replace('"interface"', '"capture"').Replace('"self_test_failed"', '"quest_id_unavailable"').Replace(
        '["count"] = 1,', "[`"count`"] = 1,`n[`"context`"] = { [`"captureType`"] = `"QUEST_OFFER_UNIDENTIFIED`", [`"stage`"] = `"capture_read`", },")
    Write-Fixture $account (Saved 'passed' '' ($oldError + "`n" + $notice))
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Diagnóstico: 0 erros desde o autoteste', 'AVISO ESPERADO: quest_id_unavailable ×1',
        'RESULTADO: APROVADO')
    Write-Fixture $account (Saved 'passed' '' ($oldError + "`n" + $notice.Replace('QUEST_OFFER_UNIDENTIFIED', 'QUEST_OFFERED')))
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('ERRO: capture/quest_id_unavailable ×1', '1 erros no Diagnóstico')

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

    # CVar, janela temporal e atribuição pela pilha do mesmo registro.
    Remove-Item -LiteralPath $second -Force
    Remove-Item -LiteralPath $taint -Force
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: SEM EVIDÊNCIA .*taintLog 0', 'RESULTADO: APROVADO')
    # 0.56.4: tamanho do conjunto de itens novos já vistos.
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0, ["newItemsBytes"] = 48, ["newItemsKeys"] = 3,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Itens novos já vistos: 3 no personagem do teste; 48 bytes na conta', 'RESULTADO: APROVADO')
    # 0.57.1: linha do tempo dos itens novos na última entrada no mundo; brilho sem autorização reprova.
    $timeline = @'
["newItemsTimeline"] = {
["kind"] = "login",
["at"] = 1795000000,
["version"] = "0.57.1",
["stages"] = {
{ ["s"] = "entrada", ["t"] = 0, ["game"] = 0, ["items"] = 0, ["guid"] = 0, ["wait"] = 0, ["lit"] = 0, ["unauth"] = 0, }, -- [1]
{ ["s"] = "pintura", ["t"] = 1250, ["game"] = 30, ["items"] = 30, ["guid"] = 28, ["wait"] = 2, ["lit"] = 0, ["unauth"] = 0, }, -- [2]
},
},
'@
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0,' $brokenEvent $timeline)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Itens novos na última entrada no mundo \(login, .*NerdWow 0\.57\.1\):',
        'entrada \+0\.0 s: 0 marcados pelo jogo', 'primeira pintura \+1\.3 s: 30 marcados pelo jogo, 30 casas com item \(28 com GUID\), 2 esperando GUID, 0 com brilho visível \(0 sem autorização\)',
        'RESULTADO: APROVADO')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0,' $brokenEvent ($timeline -replace '\["lit"\] = 0, \["unauth"\] = 0, \}, -- \[2\]', '["lit"] = 24, ["unauth"] = 24, }, -- [2]'))
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 1 @('24 com brilho visível \(24 sem autorização\)',
        "RESULTADO: REPROVADO — .*24 casa\(s\) com brilho sem autorização em 'pintura'")
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: taintLog 1 no início; nenhum taint\.log disponível')
    # 0.16.2: CVar ligada pelo autoteste, restauração após a recarga e recusa da API.
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0, ["taintLogApplied"] = 1, ["taintLogControl"] = "applied", ["taintLogRestored"] = "restored",')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: taintLog 0 no início; ligado pelo autoteste em 1; valor original restaurado após a recarga; nenhum taint\.log disponível')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0, ["taintLogApplied"] = 1, ["taintLogControl"] = "applied",')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('ligado pelo autoteste em 1; restauração pendente até a próxima recarga')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0, ["taintLogControl"] = "refused:rejected",')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Taint: SEM EVIDÊNCIA .*não conseguiu ligar \(rejected\)\)\. A API recusou.*/console taintLog 1 a cada login')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 0,')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Manter o registro de taint')

    $dirty = '["taintLog"] = 1, ["sessionContaminated"] = true, ["taintStartedAt"] = {0}, ["taintEndedAt"] = {1}, ["taintLogAtExit"] = 1,' -f ($started + 10), ($started + 100)
    Write-Fixture $account (Saved 'passed' '' $oldError $dirty)
    $header = 'Execution tainted by NerdWow while reading bagID - Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua:1 OpenAllBags()'
    $frame = 'Interface\AddOns\NerdWow\Integration\SelfTest.lua:42 NerdWowSelfTestOpenNativeBags()'
    $expected = "$(Stamp 20)  $header`n$(Stamp 20)      $frame`n"
    Write-Taint $taint $expected
    Expect (Invoke-Reader @('-RetailPath', $retail)) 0 @('Sessão marcada pelo autoteste', 'taintLog 1 no início, 1 ao sair', 'Taint atribuído ao autoteste: 1')

    Write-Taint $taint ($expected + "$(Stamp 20)  An action was blocked in combat because of taint from NerdWow - UseContainerItem()`n")
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('1 registros inesperados', 'TAINT: .*UseContainerItem', 'Taint atribuído ao autoteste: 1')

    Write-Taint $taint ($expected + "$(Stamp 120)  An action was blocked because of taint from OutroAddon - UseAction()`n")
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('1 registros inesperados', 'TAINT: .*OutroAddon', 'Taint atribuído ao autoteste: 1')

    Write-Taint $taint "$(Stamp 125)  $header`n$(Stamp 125)      $frame`n"
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('1 registros inesperados', 'Taint atribuído ao autoteste: 0')

    Write-Taint $taint ($expected.Replace('tainted by NerdWow', 'tainted by OutroAddon'))
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('TAINT: .*OutroAddon', 'Taint atribuído ao autoteste: 0')

    Write-Taint $taint $expected
    Write-Taint ($taint + '.old') "$(Stamp 110)  An action was blocked because of taint from NerdWow - UseAction()`n"
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('TAINT: .*UseAction', 'Taint atribuído ao autoteste: 1')
    Remove-Item -LiteralPath ($taint + '.old') -Force

    $incomplete = '["taintLog"] = 1, ["sessionContaminated"] = true, ["taintStartedAt"] = {0},' -f ($started + 10)
    Write-Fixture $account (Saved 'passed' '' $oldError $incomplete)
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('intervalo da sessão do autoteste incompleto', 'Taint atribuído ao autoteste: 0')
    Remove-Item -LiteralPath $taint -Force

    # A variante continua visível. O diário fica fora da leitura.
    $variantFailure = '{ ["scene"] = "vendedor", ["variant"] = "desligada", ["textSize"] = 100, ["check"] = "bags_clear" },'
    Write-Fixture $account (Saved 'failed' $variantFailure $oldError '["taintLog"] = 1,' 'os.exit(99)')
    $result = Invoke-Reader @('-RetailPath', $retail)
    Expect $result 1 @('REPROVADO: vendedor · bolsa desligada · texto 100% · bags_clear')
    Assert ($result.Text -notmatch 'VENDA|diário ilegível') 'O leitor interpretou o diário'

    # Tema da abertura na falha e temas exercitados na execução (campos aditivos da 0.17.0).
    $themeFailure = '{ ["scene"] = "bolsa_vendedor", ["variant"] = "ligada", ["theme"] = "druid", ["textSize"] = 140, ["check"] = "overlap" },'
    Write-Fixture $account (Saved 'failed' $themeFailure $oldError '["taintLog"] = 1, ["themes"] = { "neutral", "quelthalas", "alliance", "horde", "druid", "hunter" },')
    Expect (Invoke-Reader @('-RetailPath', $retail)) 1 @('REPROVADO: bolsa_vendedor · bolsa ligada · tema Druida · texto 140% · overlap',
        "Temas exercitados \(6\): Neutro, Quel'Thalas, Aliança, Horda, Druida, Caçador")

    # Prints da 0.19.0: cada cena ligada ao arquivo do cliente (até 5 s depois do pedido), sem mexer na pasta.
    $shotTime = [DateTimeOffset]::FromUnixTimeSeconds($started + 30).ToLocalTime().DateTime
    $askedA = $shotTime.ToString('MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    $askedB = $shotTime.AddSeconds(20).ToString('MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    $savedA = $shotTime.AddSeconds(1).ToString('MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    $shotsField = ('["taintLog"] = 1, ["shotScale"] = 0.64, ["scaleControl"] = "applied", ["uiScaleRestored"] = "restored", ["hudBar"] = 61.5, ["shotInterfaceScale"] = 80, ["shots"] = {{ {{ ["scene"] = "livro_general", ["theme"] = "nerdistorias", ["textSize"] = 85, ["stamp"] = "{0}", ["outcome"] = "ok", ["rect"] = {{ ["left"] = 400, ["top"] = 160, ["width"] = 1140, ["height"] = 610 }} }},' +
        ' {{ ["scene"] = "edicao", ["theme"] = "horde", ["textSize"] = 130, ["stamp"] = "{1}", ["outcome"] = "timeout" }}, }},') -f $askedA, $askedB
    Write-Fixture $account (Saved 'passed' '' $oldError $shotsField)
    $screens = Join-Path $retail 'Screenshots'
    Write-Fixture (Join-Path $screens "WoWScrnShot_$savedA.jpg") 'jpg'
    Write-Fixture (Join-Path $screens 'WoWScrnShot_010101_000000.jpg') 'antigo'
    $before = Snapshot $screens
    # Cada print novo sem uma referência fica pendente, inclusive sem captura do mockup.
    $compareDir = Join-Path $fixtureRoot 'comparacao'
    $registry = Join-Path $fixtureRoot 'aprovados.json'
    Write-Fixture $registry '{"schemaVersion":1,"scenes":[]}'
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare')) 1 @('Prints: 1 de 2 encontrados','print obrigatório ausente · edicao')
    Write-Fixture $account (Saved 'passed' '' $oldError '["shotsExpected"] = 2,')
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare')) 1 @('Capturas incompletas: 2 previstas e 0 registradas')
    $oneShot=$shotsField.Substring(0,$shotsField.IndexOf(' { ["scene"] = "edicao"'))+' },'
    Write-Fixture $account (Saved 'passed' '' $oldError $oneShot)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoMockupCapture', '-CompareOutDir', $compareDir, '-ApprovedFile', $registry)) 0 @("Prints: 1 de 1 encontrados em '.*Screenshots'",
        'Escala dos prints: uiScale 0\.64 · referência 0,64 · aplicada · escala do jogador devolvida \(restored\)',
        'Barra de micro menu e bolsas da Blizzard: topo a 61\.5 unidades da base',
        'Escala da interface do NerdWow nos prints: 80% · referência 80%',
        "livro_general · tema Nerdistórias · texto 85% → WoWScrnShot_$savedA\.jpg",
        'Prints × referência aprovada do jogo:', 'PAR 1 de 1: livro_general · tema nerdistorias · texto 85% → aguardando aprovação', 'AVISO: a comparação visual leva alguns minutos', 'Tempo da comparação: .* para 1 cenas', 'Relatório: .*relatorio\.html',
        'COMPARAÇÃO VISUAL AGUARDANDO APROVAÇÃO')
    $compareInput = [IO.File]::ReadAllText((Join-Path $compareDir 'entrada.json'), [Text.UTF8Encoding]::new($false)) | ConvertFrom-Json
    Assert ($compareInput.screenWidth -eq 3440 -and $compareInput.shots[0].rect.left -eq 400 -and $compareInput.shots[0].rect.height -eq 610 -and
        $compareInput.shots[0].uiScale -eq 0.64 -and $compareInput.shots[0].interfaceScale -eq 80) 'Retângulo ou escala da cena fora da entrada do comparador'
    $latest = [IO.File]::ReadAllText((Join-Path $fixtureRoot 'relatorios\ultimo-relatorio.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    Assert ($latest.status -eq 'aguardando aprovação' -and $latest.pairs[0].status -eq 'aguardando aprovação' -and $latest.pairs[0].stamp -eq $savedA -and $latest.pairs[0].requestedStamp -eq $askedA) 'Relatório persistente perdeu veredito ou carimbos'
    $markdown = [IO.File]::ReadAllText((Join-Path $fixtureRoot 'relatorios\ultimo-relatorio.md'), [Text.Encoding]::UTF8)
    Assert ($markdown.Contains("WoWScrnShot_$savedA.jpg") -and $markdown.Contains('Condição: aguardando aprovação') -and $markdown.Contains('Distância do mockup')) 'Resumo Markdown incompleto'
    Assert ((Snapshot $screens) -eq $before) 'O leitor alterou a pasta de prints'
    # 0.59.1: leitura interrompida. A próxima, na mesma pasta, retoma (notas já feitas valem) e avisa; interrompida antes
    # da primeira cena, recomeça com aviso. Só a comparação inteira entra na média de tempo desta máquina.
    $timings = Join-Path $fixtureRoot 'relatorios\tempos-comparacao.json'
    Assert (@([IO.File]::ReadAllText($timings, [Text.Encoding]::UTF8) | ConvertFrom-Json | ForEach-Object { $_ }).Count -eq 1) 'Tempo da comparação não registrado'
    $progressFile = Join-Path $compareDir 'progresso.json'
    $progress = [IO.File]::ReadAllText($progressFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $progress.stage = 'distância do mockup'; $progress.index = 1; $progress.pairs[0].mockup = $null
    [IO.File]::WriteAllText($progressFile, ($progress | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoMockupCapture', '-CompareOutDir', $compareDir, '-ApprovedFile', $registry)) 0 @(
        "parou em 'distância do mockup' \(cena 1 de 1", 'Retomando de onde parou', 'RETOMADA: 1 de 1 cenas', 'retomada: só a parte que faltava')
    Assert (@([IO.File]::ReadAllText($timings, [Text.Encoding]::UTF8) | ConvertFrom-Json | ForEach-Object { $_ }).Count -eq 1) 'A retomada entrou na média de tempo'
    $progress = [IO.File]::ReadAllText($progressFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $progress.stage = 'inicialização'; $progress.index = 0; $progress.pairs = @()
    [IO.File]::WriteAllText($progressFile, ($progress | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoMockupCapture', '-CompareOutDir', $compareDir, '-ApprovedFile', $registry)) 0 @(
        "parou em 'inicialização' antes da primeira cena", 'A comparação recomeça', 'PAR 1 de 1: ', 'média nesta máquina .* em 2 leitura')
    $candidateDir = Join-Path $fixtureRoot 'candidatos'
    Expect (Invoke-Reader @('-RetailPath',$retail,'-SomenteCapturas','-CompareOutDir',$candidateDir)) 0 @('Último relatório:')
    $candidate = Get-Content -LiteralPath (Join-Path $candidateDir 'entrada.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($candidate.version -eq $latest.version -and @($candidate.shots).Count -eq 1 -and
        $candidate.shots[0].file -eq (Join-Path $screens "WoWScrnShot_$savedA.jpg")) 'A candidata à aprovação deve vir da última execução'
    $blockedOutput = Join-Path $fixtureRoot 'saida-bloqueada'
    Write-Fixture $blockedOutput 'arquivo no lugar do diretório'
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoMockupCapture', '-CompareOutDir', $blockedOutput)) 2 @('Erro no leitor:', 'Último relatório:')
    $failureReport = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($failureReport.status -eq 'comparação não concluída' -and $failureReport.version -eq '0.15.0' -and $failureReport.reason -match '^Erro no leitor:') 'O relatório deve identificar a falha de preparação'
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 1 @('RESULTADO: REPROVADO.*comparação visual obrigatória não executada')
    Assert ((Invoke-Reader @('-RetailPath', $retail, '-NoCompare')).Text -notmatch 'Prints × mockup') 'Comparação feita com -NoCompare'
    # Um arquivo ausente não desloca os pares seguintes.
    $adjacent=$shotsField.Replace($askedB,$savedA).Replace('livro_general','missoes_busca').Replace('edicao','missoes_registro').Replace('timeout','ok')
    Write-Fixture $account (Saved 'passed' '' $oldError $adjacent)
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare')) 1 @('missoes_busca .*sem arquivo',"missoes_registro .*WoWScrnShot_$savedA")
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoMockupCapture','-CompareOutDir',$compareDir)) 1 @('Último relatório:')
    $latest = [IO.File]::ReadAllText((Join-Path $fixtureRoot 'relatorios\ultimo-relatorio.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    $missing = $latest.pairs | Where-Object scene -eq 'missoes_busca'
    Assert ($missing.status -eq 'reprovado' -and $null -eq $missing.print -and $missing.requestedStamp -eq $askedA) 'Print obrigatório ausente não registrado'
    $oldAt = $started - 90
    $oldStamp = [DateTimeOffset]::FromUnixTimeSeconds($oldAt).ToLocalTime().ToString('MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture)
    $oldFile = Join-Path $screens "WoWScrnShot_$oldStamp.jpg"
    $unrelated = Join-Path $screens ('WoWScrnShot_' + [DateTimeOffset]::FromUnixTimeSeconds($oldAt + 1).ToLocalTime().ToString('MMddyy_HHmmss',[Globalization.CultureInfo]::InvariantCulture) + '.jpg')
    Write-Fixture $oldFile 'autoteste anterior'
    Write-Fixture $unrelated 'print manual'
    $olderRun = ('{{["startedAt"]={0},["finishedAt"]={1},["shots"]={{{{["stamp"]="{2}",["at"]={3},["outcome"]="ok"}},}},}},' -f ($oldAt-10),($oldAt+10),$oldStamp,$oldAt)
    $cleanupRun = (Saved 'passed' '' $oldError $shotsField).Replace('}, -- [2]', "}, -- [2]"+[Environment]::NewLine+$olderRun)
    Write-Fixture $account $cleanupRun
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare','-ListarPrintsSemCarimbo')) 1 @('Último relatório:','Print antigo sem carimbo comprovado')
    Assert (Test-Path -LiteralPath $oldFile) 'Print histórico removido sem a opção'
    Write-Fixture $registry ('{{"schemaVersion":1,"scenes":[{{"file":"WoWScrnShot_{0}.jpg"}}]}}' -f $oldStamp)
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare','-LimparPrintsAntigos','-ApprovedFile',$registry,'-ReferenceDir',$screens)) 1 @('Limpeza de prints: 0 arquivo\(s\)')
    Assert (Test-Path -LiteralPath $oldFile) 'A limpeza apagou uma referência aprovada'
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare','-LimparPrintsAntigos')) 1 @('Limpeza de prints: 1 arquivo\(s\)')
    Assert ((-not (Test-Path -LiteralPath $oldFile)) -and (Test-Path -LiteralPath $unrelated) -and (Test-Path -LiteralPath (Join-Path $screens "WoWScrnShot_$savedA.jpg"))) 'A limpeza deve preservar prints manuais e da última execução'
    Write-Fixture $oldFile 'autoteste anterior'
    Write-Fixture $registry '{"schemaVersion":1,"scenes":[]}'
    $skewed = $olderRun.Replace('["at"]='+$oldAt,'["at"]='+($oldAt+2))
    # Dois nomes presentes no intervalo do pedido até a confirmação são ambíguos.
    $otherStamp = [IO.Path]::GetFileNameWithoutExtension($unrelated).Substring('WoWScrnShot_'.Length)
    $ambiguous = $skewed.Replace('["outcome"]=',('["confirmed"]="'+$otherStamp+'",["outcome"]='))
    Write-Fixture $account ((Saved 'passed' '' $oldError $oneShot).Replace('}, -- [2]', "}, -- [2]"+[Environment]::NewLine+$ambiguous))
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoCompare','-LimparPrintsAntigos')) 1 @('Limpeza de prints: 0 arquivo')
    Assert ((Test-Path -LiteralPath $oldFile) -and (Test-Path -LiteralPath $unrelated)) 'Dois arquivos candidatos devem ficar intactos'
    $auto = (Saved 'passed' '' $oldError $oneShot).Replace('}, -- [2]', "}, -- [2]"+[Environment]::NewLine+$skewed)
    Write-Fixture $account $auto
    Expect (Invoke-Reader @('-RetailPath',$retail,'-NoMockupCapture','-CompareOutDir',$compareDir,'-ApprovedFile',$registry)) 0 @('savedvariables_size','Limpeza de prints: 1 arquivo')
    Assert ((-not (Test-Path -LiteralPath $oldFile)) -and (Test-Path -LiteralPath $unrelated) -and (Test-Path -LiteralPath (Join-Path $screens "WoWScrnShot_$savedA.jpg"))) 'Limpeza automática fora da rodada anterior'
    $bankShot = ('["taintLog"] = 1, ["bankEvidence"] = {{ "movimentos confirmados: 4", "junções revertidas: 1" }}, ["shots"] = {{ {{ ["scene"] = "autoteste_bancos", ["stamp"] = "{0}", ["outcome"] = "ok" }}, }},') -f $askedA
    Write-Fixture $account (Saved 'passed' '' $oldError $bankShot)
    $bankResult = Invoke-Reader @('-RetailPath', $retail)
    Expect $bankResult 0 @('Banco: movimentos confirmados: 4','Banco: junções revertidas: 1','autoteste_bancos → WoWScrnShot_')
    Assert ($bankResult.Text -notmatch 'Prints × mockup') 'Print real misturado ao comparador'
    # 0.24.3: print além do limite do gravador (shotsDropped) e arquivo da janela da execução sem registro reprovam.
    $orphan = Join-Path $screens ('WoWScrnShot_' + $shotTime.AddSeconds(50).ToString('MMddyy_HHmmss', [Globalization.CultureInfo]::InvariantCulture) + '.jpg')
    Write-Fixture $orphan 'perdido'
    Write-Fixture $account (Saved 'passed' '' $oldError ($shotsField + ' ["shotsDropped"] = 9, ["notesDropped"] = 2,'))
    $lost = Invoke-Reader @('-RetailPath', $retail, '-NoCompare')
    Expect $lost 1 @('PRINTS PERDIDOS: 9 print\(s\) tirados além do limite do relatório', '\(\+2 notas além do limite gravado\)',
        "PRINTS SEM REGISTRO: 1 arquivo\(s\) da execução sem entrada no relatório \($([regex]::Escape((Split-Path $orphan -Leaf)))\)")
    Assert ($lost.Text -notmatch 'WoWScrnShot_010101_000000\.jpg\)') 'Print antigo, fora da execução, acusado como sem registro'
    Remove-Item -LiteralPath $orphan -Force
    Write-Fixture $account (Saved 'passed' '' $oldError $shotsField)
    $passed++

    # Relatório ainda não gravado: seis prints novos depois da última gravação do SavedVariables.
    (Get-Item -LiteralPath $account).LastWriteTime = (Get-Date).AddHours(-1)
    $fresh = @()
    for ($i = 0; $i -lt 6; $i++) {
        $name = Join-Path $screens ('WoWScrnShot_' + (Get-Date).AddSeconds($i).ToString('MMddyy_HHmmss') + "_n$i.jpg")
        Write-Fixture $name 'novo'; $fresh += $name
    }
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 2 @('RELATÓRIO NÃO GRAVADO: \d+ prints de', 'próximo /reload ou ao sair do personagem',
        'RESULTADO: RELATÓRIO NÃO GRAVADO')
    foreach ($name in $fresh) { Remove-Item -LiteralPath $name -Force }

    # Sentinela passivo: casos observados, reprovação com evidência, casos aguardando e custo medido.
    $sentinel = @'
["sentinel"] = {
["cases"] = {
["combat_dialog"] = { ["passed"] = 1, ["failed"] = 0, ["last"] = { ["status"] = "passed", ["version"] = "0.20.0", ["at"] = 1795000100, ["scene"] = "missao", ["shot"] = "121126_101010", ["evidence"] = { "HUD e câmera restaurados; escudo visível: não", "diálogo do NerdWow visível", }, }, },
["buyback"] = { ["passed"] = 0, ["failed"] = 1, ["last"] = { ["status"] = "failed", ["version"] = "0.20.0", ["at"] = 1795000200, ["scene"] = "vendedor", ["evidence"] = { "recompra não gravada no diário", "código invalid_payload", }, }, },
},
["perf"] = { ["version"] = "0.20.0", ["events"] = 40, ["totalMs"] = 1.2, ["maxMs"] = 0.09, },
},
'@
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,' $brokenEvent $sentinel)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 1 @('Sentinela passivo: 2 de 33 casos observados; 31 aguardando',
        'Combate com conversa, missão ou comércio abertos: aprovado em .* \(versão 0\.20\.0, cena missao; 1 aprovações, 0 reprovações\) · print WoWScrnShot_121126_101010',
        'HUD e câmera restaurados', 'Recompra pelo pergaminho \(MERCHANT_BUYBACK\): REPROVADO', 'código invalid_payload',
        'aguardando: Missão de cartaz', 'aguardando: Organizar \(SortBags\)', 'Custo medido na versão 0\.20\.0: 40 eventos, 1\.2 ms no total, média 0\.03 ms, máximo 0\.09 ms',
        'RESULTADO: REPROVADO — .*sentinela reprovou: Recompra pelo pergaminho')
    # Só aprovações: o sentinela não reprova; sem execução do autoteste, o sentinela ainda aparece.
    $onlyPassed = $sentinel -replace '\["buyback"\][^\n]*\n', ''
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,' $brokenEvent $onlyPassed)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Sentinela passivo: 1 de 33', 'RESULTADO: APROVADO')
    # Observação de versão anterior à instalada (## Version do TOC): histórico, não reprova (0.23.0; no Retail, o
    # secret_capture reprovado na 0.21.0 reprovava a leitura da 0.22.0).
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n## Version: 0.22.0`n"
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,' $brokenEvent $sentinel)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Recompra pelo pergaminho \(MERCHANT_BUYBACK\): REPROVADO',
        'observado na versão anterior 0\.20\.0; aguarda observação na 0\.22\.0 \(não reprova\)', 'RESULTADO: APROVADO')
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n## Version: 0.20.0`n"
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 1 @('RESULTADO: REPROVADO — .*sentinela reprovou: Recompra pelo pergaminho')
    # 0.26.1: bloqueio do NerdWow (caso genérico addon_blocked) em destaque; na versão instalada reprova, em versão
    # anterior é histórico. Sem bloqueio gravado, a linha diz que não há nenhum.
    $blockedCase = @'
["addon_blocked"] = { ["passed"] = 0, ["failed"] = 2, ["last"] = { ["status"] = "failed", ["version"] = "0.20.0", ["at"] = 1795000300, ["scene"] = "entrada no jogo", ["evidence"] = { "ADDON_ACTION_FORBIDDEN: função não informada pelo jogo", "aberto: entrada no jogo", "pilha do NerdWow no aviso: Integration/MinimapFrame.lua:712, Bootstrap.lua:458", "versão 0.20.0; fora de combate", }, }, },
'@
    $withBlocked = $onlyPassed -replace '(\["cases"\] = \{\r?\n)', ('$1' + $blockedCase.Replace('$', '$$') + "`n")
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,' $brokenEvent $withBlocked)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 1 @('!!! BLOQUEIO DO NERDWOW NA VERSÃO 0\.20\.0: 2 registro\(s\) no total; o último em .* \(cena entrada no jogo\) !!!',
        'ADDON_ACTION_FORBIDDEN: função não informada pelo jogo', 'Integration/MinimapFrame\.lua:712',
        'RESULTADO: REPROVADO — .*ação bloqueada ou proibida do NerdWow na versão 0\.20\.0')
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n## Version: 0.20.1`n"
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Bloqueios do NerdWow: o último foi na versão anterior 0\.20\.0, .*aguarda a 0\.20\.1 \(não reprova\)',
        'RESULTADO: APROVADO')
    Write-Fixture $account (Saved 'passed' '' $oldError '["taintLog"] = 1,' $brokenEvent $onlyPassed)
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Bloqueios do NerdWow \(ADDON_ACTION_BLOCKED/FORBIDDEN\): nenhum registrado\.')
    $bankRun = '["bankKind"] = "banco", ["bankEvidence"] = {"banco: ida e volta"}, ["taintLog"] = 1,'
    $separateProofs = @'
{ ["bankKind"] = "bando", ["status"] = "failed", ["startedAt"] = 1795000200, ["bankEvidence"] = {"bando: nenhum espaço compatível"}, },
{ ["bankKind"] = "guilda", ["status"] = "passed", ["startedAt"] = 1795000100, ["bankEvidence"] = {"guilda: junção revertida"}, },
'@
    $report = (Saved 'passed' '' $oldError $bankRun).Replace('}, -- [2]', ('}, -- [2]' + "`n" + $separateProofs))
    Write-Fixture $account $report
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 0 @('Banco do personagem · passed', 'banco: ida e volta',
        'Bando de Guerra · failed', 'bando: nenhum espaço compatível', 'Banco da guilda · passed', 'guilda: junção revertida')
    Write-Fixture $toc "## Interface: 120107`n## Title: NerdWow`n"
    Write-Fixture $account ("NerdWow_SelfTest = {`n[`"schemaVersion`"] = 1,`n" + $onlyPassed + "[`"runs`"] = {`n},`n}`n")
    Expect (Invoke-Reader @('-RetailPath', $retail, '-NoCompare')) 2 @('Sentinela passivo: 1 de 33', 'sem execução gravada')
    $lastReport = Get-Content -LiteralPath $reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($null -eq $lastReport.version -and $lastReport.reason -match 'sem execução gravada') 'Falha manteve dados do relatório anterior'
    # 0.55.1: o relatório sem execução diz isso; a execução lida e o caminho do relatório aparecem antes do resto; o relatório
    # já é desta execução antes da comparação; print não tirado por falta de lugar reprova; falha de gravação nunca fica muda.
    $markdownNone = [IO.File]::ReadAllText((Join-Path $fixtureRoot 'relatorios\ultimo-relatorio.md'), [Text.Encoding]::UTF8)
    Assert ($markdownNone.Contains('Autoteste — nenhuma execução lida')) 'Relatório sem execução sem aviso claro'
    Write-Fixture $account (Saved 'passed' '' $oldError '["shotsRefused"] = 3,')
    $early = Invoke-Reader @('-RetailPath', $retail, '-NoCompare')
    Expect $early 1 @('PRINTS NÃO TIRADOS: 3 cena\(s\)', 'prints não tirados \(relatório cheio\)', 'Relatório: .*ultimo-relatorio\.md',
        'Último relatório: .*\(gravado em ')
    $readAt = $early.Text.IndexOf('Execução lida: NerdWow 0.15.0')
    Assert ($readAt -ge 0 -and $readAt -lt $early.Text.IndexOf('Autoteste de ')) "Execução lida não aparece no início:`n$($early.Text)"
    $blockedReport = Join-Path $fixtureRoot 'relatorio-bloqueado'
    Write-Fixture $blockedReport 'arquivo no lugar da pasta'
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $reader -RetailPath $retail -NoCompare -CompareReportDir $blockedReport 2>&1
    $code = $LASTEXITCODE
    $text = (@($output | ForEach-Object { [string]$_ }) -join "`n")
    Assert ($code -eq 2 -and $text -match 'Erro no leitor:' -and $text -match 'Falha ao atualizar os relatórios' -and $text -match 'Falha ao gravar o motivo') "Falha de gravação silenciada ($code):`n$text"
    $passed++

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
