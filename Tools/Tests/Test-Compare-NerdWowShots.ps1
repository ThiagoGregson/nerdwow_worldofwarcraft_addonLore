[CmdletBinding()]
param()

# Cenários do comparador prints × mockup com imagens sintéticas em %TEMP% (sem navegador e sem jogo): par igual
# aprova, par diferente diverge, recorte pelo retângulo da cena, cena sem par com motivo, exceção com motivo
# não reprova, exceção sem motivo é recusada e as imagens lidas não mudam.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Add-Type -AssemblyName System.Drawing
$tool = Join-Path (Split-Path -Parent $PSScriptRoot) 'Compare-NerdWowShots.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-compare-tests-' + [guid]::NewGuid().ToString('N'))
$utf8 = New-Object Text.UTF8Encoding($false)
$passed = 0

function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
# Desenho de teste: fundo em degradê, painel, faixas e texto. $Shift desloca, $Tint muda a cor do painel.
function New-Image([string]$Path, [int]$Width, [int]$Height, [int]$OffsetX = 0, [int]$OffsetY = 0, [string]$Tint = '#2e5d3a', [switch]$Broken) {
    $bitmap = New-Object Drawing.Bitmap $Width, $Height
    $g = [Drawing.Graphics]::FromImage($bitmap)
    try {
        $g.Clear([Drawing.Color]::FromArgb(20, 17, 13))
        $panel = New-Object Drawing.Rectangle ($OffsetX + 40), ($OffsetY + 30), 400, 260
        $brush = New-Object Drawing.Drawing2D.LinearGradientBrush $panel, ([Drawing.ColorTranslator]::FromHtml($Tint)), ([Drawing.Color]::FromArgb(14, 30, 20)), 90.0
        $g.FillRectangle($brush, $panel)
        $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(180, 150, 90)), 3
        $g.DrawRectangle($pen, $panel)
        for ($i = 0; $i -lt 6; $i++) {
            $y = $OffsetY + 70 + $i * 34
            $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(230, 220, 190))), ($OffsetX + 70), $y, 160 + 20 * ($i % 3), 10)
            $g.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(120, 200, 140))), ($OffsetX + 380), ($y - 4), 18, 18)
        }
        if ($Broken) {
            $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, 40, 40))), ($OffsetX + 60), ($OffsetY + 150), 300, 120)
        }
        $bitmap.Save($Path, [Drawing.Imaging.ImageFormat]::Png)
    } finally { $g.Dispose(); $bitmap.Dispose() }
}
function Invoke-Tool([string[]]$Arguments) {
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tool @Arguments 2>&1
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = (@($output | ForEach-Object { [string]$_ }) -join "`n") }
}
function Expect($Result, [int]$Code, [string[]]$Patterns) {
    Assert ($Result.Code -eq $Code) "Código esperado $Code, obtido $($Result.Code):`n$($Result.Text)"
    foreach ($pattern in $Patterns) { Assert ($Result.Text -match $pattern) "Saída sem '$pattern':`n$($Result.Text)" }
    $script:passed++
}
function Snapshot([string]$Folder) {
    return (@(Get-ChildItem -LiteralPath $Folder -File | Sort-Object Name | ForEach-Object {
        $_.Name + ':' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }) -join "`n")
}

try {
    $images = Join-Path $root 'imagens'; New-Item -ItemType Directory -Path $images -Force | Out-Null
    New-Image (Join-Path $images 'jogo.png') 520 340
    New-Image (Join-Path $images 'igual.png') 520 340
    New-Image (Join-Path $images 'diferente.png') 520 340 -Tint '#7a2a8a' -Broken
    # Print da tela inteira com a janela deslocada e mockup com a janela em outro lugar.
    New-Image (Join-Path $images 'tela.png') 1200 700 300 200
    New-Image (Join-Path $images 'mockup-tela.png') 900 600 100 50
    $pairs = Join-Path $root 'pairs.json'
    [IO.File]::WriteAllText($pairs, (@{
        mockupFolder = '.'; window = 'section.cw'
        pairs = @{ missoes_registro = @{ page = 'x.html' }; teste_igual = @{ page = 'x.html'; query = 'a' }; teste_diferente = @{ page = 'x.html'; query = 'b' }
            teste_excecao = @{ page = 'x.html'; query = 'c' }; teste_recorte = @{ page = 'x.html'; query = 'd' } }
        withoutPair = @{ teste_sem_par = 'Motivo registrado para a cena sem par.' }
        notReproduced = 'Tamanho do texto não reproduzível.' } | ConvertTo-Json -Depth 5), $utf8)
    $exceptions = Join-Path $root 'exceptions.json'
    [IO.File]::WriteAllText($exceptions, (@{ exceptions = @(@{ scene = 'teste_exc*'; theme = '*'; motivo = 'Desenho novo ainda não alinhado (teste).' }) } | ConvertTo-Json -Depth 5), $utf8)
    function Shot([string]$Scene, [string]$Game, [string]$Mockup, $Rect = $null, $MockupRect = $null) {
        $shot = [ordered]@{ scene = $Scene; theme = 'druid'; textSize = 100; file = (Join-Path $images $Game) }
        if ($Mockup) { $shot.mockupFile = (Join-Path $images $Mockup) }
        if ($Rect) { $shot.rect = $Rect }
        if ($MockupRect) { $shot.mockupRect = $MockupRect }
        return $shot
    }
    function Run-Case([object[]]$Shots, [string]$Name, [string]$Exceptions = $exceptions) {
        $file = Join-Path $root "$Name.json"
        [IO.File]::WriteAllText($file, (@{ screenWidth = 520; screenHeight = 340; shots = $Shots } | ConvertTo-Json -Depth 6), $utf8)
        return Invoke-Tool @('-InputFile', $file, '-OutDir', (Join-Path $root "saida-$Name"), '-PairsFile', $pairs,
            '-ExceptionsFile', $Exceptions, '-NoCapture')
    }
    # Alteração local que ocupa ~4% da janela. A faixa de busca deve reprovar.
    $band = [Drawing.Bitmap]::new((Join-Path $images 'igual.png'))
    $brush = [Drawing.Graphics]::FromImage($band)
    $brush.FillRectangle([Drawing.Brushes]::White,0,84,300,22)
    $brush.Dispose()
    $band.Save((Join-Path $images 'busca.png'),[Drawing.Imaging.ImageFormat]::Png)
    $band.Dispose()
    $blank = [Drawing.Bitmap]::new(520,340)
    $graphics = [Drawing.Graphics]::FromImage($blank)
    $graphics.Clear([Drawing.Color]::White)
    $graphics.Dispose()
    $blank.Save((Join-Path $images 'branco.png'),[Drawing.Imaging.ImageFormat]::Png)
    $blank.Dispose()
    $before = Snapshot $images
    $result = Run-Case @((Shot 'missoes_registro' 'jogo.png' 'busca.png')) 'regiao'
    Expect $result 1 @('Cabeçalho .*Abas .*Busca .*Chips .*Linhas .*Detalhes .*REPROVADO', 'Busca abaixo de 85')
    $html=[IO.File]::ReadAllText((Join-Path $root 'saida-regiao\relatorio.html'),$utf8)
    Assert ($html -match 'Cabeçalho .*Abas .*Busca .*Chips .*Linhas .*Detalhes ') 'Notas regionais ausentes'
    $regionNotes = @(([IO.File]::ReadAllText((Join-Path $root 'saida-regiao\notas.json'), $utf8) | ConvertFrom-Json))
    Assert ($regionNotes[0].status -eq 'reprovado' -and $regionNotes[0].regionScores.Busca -lt 85 -and $null -ne $regionNotes[0].ssim -and $null -ne $regionNotes[0].deltaE) 'Notas estruturadas ausentes'
    $result = Run-Case @((Shot 'missoes_registro' 'jogo.png' $null)) 'ausente'
    Expect $result 1 @('Par obrigatório ausente')
    $result = Run-Case @((Shot 'missoes_registro' 'jogo.png' 'igual.png')) 'controle'
    Expect $result 0 @('aprovado')

    # Par idêntico: aprovado, com o relatório HTML e as três imagens do par.
    $result = Run-Case @((Shot 'teste_igual' 'jogo.png' 'igual.png')) 'igual'
    Expect $result 0 @('teste_igual · tema druid · texto 100% → aprovado \(SSIM 1\.00, ΔE 0\.0\)', 'Relatório: .*relatorio\.html')
    $html = [IO.File]::ReadAllText((Join-Path $root 'saida-igual\relatorio.html'), $utf8)
    Assert ($html -match 'par01-jogo\.png' -and $html -match 'par01-mockup\.png' -and $html -match 'par01-diferenca\.png') 'Relatório sem as imagens do par'
    Assert (Test-Path (Join-Path $root 'saida-igual\par01-diferenca.png')) 'Mapa de diferença não gravado'
    $passed++

    # Par diferente: divergente, com os limites violados; reprova (código 1).
    $result = Run-Case @((Shot 'teste_diferente' 'jogo.png' 'diferente.png')) 'diferente'
    Expect $result 1 @('teste_diferente .* → divergente \(SSIM', 'ΔE médio|ΔE>10|SSIM 0')
    # A exceção histórica não permite aprovar um SSIM abaixo do limite.
    $result = Run-Case @((Shot 'teste_excecao' 'jogo.png' 'branco.png')) 'excecao-ssim'
    Expect $result 1 @('teste_excecao .* → divergente \(SSIM', 'Janela inteira .*REPROVADO', 'SSIM .* < 0\.85')
    Assert ($result.Text -notmatch 'divergente \(exceção\)') 'Exceção aprovou SSIM abaixo do limite'

    # Recorte: a janela do print (deslocada) contra a do mockup (em outro lugar) dá o mesmo desenho.
    $rect = @{ left = 300; top = 200; width = 520; height = 340 }
    $mockupRect = @{ left = 100; top = 50; width = 520; height = 340 }
    $result = Run-Case @((Shot 'teste_recorte' 'tela.png' 'mockup-tela.png' $rect $mockupRect)) 'recorte'
    Expect $result 0 @('teste_recorte .* → aprovado')
    # Sem o retângulo, a tela inteira não confere com o mockup inteiro.
    $result = Run-Case @((Shot 'teste_recorte' 'tela.png' 'mockup-tela.png')) 'sem-recorte'
    Expect $result 1 @('teste_recorte .* → divergente')

    # Sem par (motivo de pairs.json), divergência coberta por exceção (motivo) e print ausente: nenhum reprova.
    $result = Run-Case @((Shot 'teste_sem_par' 'jogo.png' $null), (Shot 'teste_excecao' 'jogo.png' 'diferente.png'),
        (Shot 'teste_igual' 'nao-existe.png' 'igual.png')) 'mistos'
    Expect $result 0 @('teste_sem_par .* → sem par · Motivo registrado para a cena sem par\.',
        'teste_excecao .* → divergente \(exceção\) .* exceção: Desenho novo ainda não alinhado \(teste\)\.',
        'teste_igual .* → sem par · print do jogo não encontrado')

    # 0.22.0: com "themes" em pairs.json, só o tema aprovado é comparado; outro tema sai sem par, com o motivo.
    $approvedPairs = Join-Path $root 'pairs-aprovado.json'
    [IO.File]::WriteAllText($approvedPairs, (@{ mockupFolder = '.'; window = 'section.cw'; themes = @('nerdistorias')
        themesPending = 'Tema aguardando revisão (teste).'; pairs = @{ teste_igual = @{ page = 'x.html'; query = 'a' } }
        withoutPair = @{}; notReproduced = 'x' } | ConvertTo-Json -Depth 5), $utf8)
    $approvedShot = Shot 'teste_igual' 'jogo.png' 'igual.png'; $approvedShot.theme = 'nerdistorias'
    $pendingShot = Shot 'teste_igual' 'jogo.png' 'diferente.png'
    $file = Join-Path $root 'aprovado.json'
    [IO.File]::WriteAllText($file, (@{ screenWidth = 520; screenHeight = 340; shots = @($approvedShot, $pendingShot) } | ConvertTo-Json -Depth 6), $utf8)
    $result = Invoke-Tool @('-InputFile', $file, '-OutDir', (Join-Path $root 'saida-aprovado'), '-PairsFile', $approvedPairs,
        '-ExceptionsFile', $exceptions, '-NoCapture')
    Expect $result 0 @('teste_igual · tema nerdistorias · texto 100% → aprovado', 'teste_igual · tema druid · texto 100% → sem par · Tema aguardando revisão \(teste\)\.')

    # Exceção sem motivo é recusada antes de comparar.
    $bad = Join-Path $root 'exceptions-sem-motivo.json'
    [IO.File]::WriteAllText($bad, '{ "exceptions": [ { "scene": "*", "theme": "*" } ] }', $utf8)
    Expect (Run-Case @((Shot 'teste_igual' 'jogo.png' 'igual.png')) 'sem-motivo' $bad) 2 @('exceção sem cena, tema ou motivo')

    # As exceções versionadas do repositório têm motivo, uma por cena do livro.
    $repo = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Compare\exceptions.json'), $utf8) | ConvertFrom-Json
    foreach ($rule in @($repo.exceptions)) { Assert ([bool]$rule.motivo) 'Exceção versionada sem motivo' }
    $repoPairs = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Compare\pairs.json'), $utf8) | ConvertFrom-Json
    foreach ($scene in 'conversa', 'missao_oferta', 'missao_progresso', 'missao_conclusao', 'vendedor', 'bolsa_vendedor', 'bolsa', 'edicao') {
        Assert ([bool]$repoPairs.withoutPair.PSObject.Properties[$scene]) "Cena do autoteste sem par nem motivo: $scene"
    }
    foreach ($scene in 'livro_general', 'livro_cards', 'livro_themes', 'livro_profiles') { Assert ([bool]$repoPairs.pairs.PSObject.Properties[$scene]) "Livro sem par: $scene" }
    foreach ($window in 'livro', 'sobre', 'itens_conta', 'organizador') {
        foreach ($level in 'leve', 'forte') {
            $scene = "${window}_fosco_$level"
            Assert ([bool]$repoPairs.pairs.PSObject.Properties[$scene]) "Janela com fosco sem par: $scene"
            Assert (@($repo.exceptions | Where-Object scene -eq $scene).Count -eq [int]($window -in 'livro','sobre')) "Política de exceção incorreta: $scene"
        }
    }
    # 0.24.3: toda cena com print literal no autoteste tem par ou motivo; as notificações têm par (a 0.24.2 perdeu os
    # 9 prints delas pelo limite do gravador, e o comparador nunca as mostrou).
    $selfTestLua = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'NerdWow\Integration\SelfTest.lua'), $utf8)
    $shotScenes = @([regex]::Matches($selfTestLua, 'shot\("([a-z_]+)"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    Assert ($shotScenes.Count -ge 7) "Cenas com print não encontradas no autoteste: $($shotScenes -join ',')"
    foreach ($scene in $shotScenes) {
        Assert ([bool]$repoPairs.pairs.PSObject.Properties[$scene] -or [bool]$repoPairs.withoutPair.PSObject.Properties[$scene]) "Cena com print sem par nem motivo: $scene"
    }
    foreach ($scene in 'notificacoes', 'notificacoes_historico') { Assert ([bool]$repoPairs.pairs.PSObject.Properties[$scene]) "Notificações sem par: $scene" }
    # 0.21.0: sem exceção genérica; cada cena do livro divergente tem a própria, com motivo.
    foreach ($rule in @($repo.exceptions)) { Assert (-not ([string]$rule.scene).Contains('*')) "Exceção genérica de cena: $($rule.scene)" }
    # 0.22.0: só o Nerdistórias está aprovado; pares e exceções versionados não dependem dos outros temas.
    Assert ((@($repoPairs.themes) -join ',') -eq 'nerdistorias') "Temas da comparação: $(@($repoPairs.themes) -join ',')"
    Assert ([bool]$repoPairs.themesPending) 'pairs.json sem o motivo dos temas fora da comparação'
    foreach ($scene in 'economia_personagem', 'economia_conta', 'economia_moedas', 'economia_reputacao', 'colecoes_montarias', 'colecoes_busca', 'colecoes_transmog', 'colecoes_conquistas', 'missoes_registro', 'missoes_busca') {
        Assert ([bool]$repoPairs.pairs.PSObject.Properties[$scene]) "Cena de economia sem par: $scene"
    }
    foreach ($rule in @($repo.exceptions)) { Assert ([string]$rule.theme -eq 'nerdistorias') "Exceção fora do tema aprovado: $($rule.scene)/$($rule.theme)" }
    $passed++

    Assert ((Snapshot $images) -eq $before) 'O comparador alterou as imagens lidas'
    $passed++
    Write-Output "$passed cenários do comparador prints × mockup aprovados; imagens lidas preservadas."
} finally {
    $absolute = [IO.Path]::GetFullPath($root)
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if ($absolute.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $absolute) -match '^NerdWow-compare-tests-[a-f0-9]{32}$') {
        if (Test-Path -LiteralPath $absolute) { Remove-Item -LiteralPath $absolute -Recurse -Force }
    }
}
