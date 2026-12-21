[CmdletBinding()]
param()

# Testa a régua de referências e o diagnóstico do mockup com imagens sintéticas.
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
    $manifest = Join-Path $root 'aprovados.json'
    $baseline = @(
        @{ scene='missoes_registro'; theme='druid'; textSize=100; version='0.47.2'; file='igual.png' },
        @{ scene='teste_recorte'; theme='druid'; textSize=100; version='0.47.2'; file='mockup-tela.png';
            rect=@{ left=100; top=50; width=520; height=340 } }
    )
    function Shot($Scene,$Game,$Mockup='diferente.png',$Theme='druid',$Size=100) {
        return @{ scene=$Scene; theme=$Theme; textSize=$Size; file=(Join-Path $images $Game); mockupFile=(Join-Path $images $Mockup); uiScale=0.64; interfaceScale=80 }
    }
    function Run-Case([object[]]$Shots,[string]$Name,[string]$PairsPath=$pairs) {
        $file=Join-Path $root "$Name.json"
        [IO.File]::WriteAllText($file, (@{screenWidth=520; screenHeight=340; shots=$Shots} | ConvertTo-Json -Depth 6), $utf8)
        return Invoke-Tool @('-InputFile',$file,'-OutDir',(Join-Path $root "saida-$Name"),'-PairsFile',$PairsPath,
            '-ApprovedFile',$manifest,'-ReferenceDir',$images,'-NoCapture')
    }
    function Notes($Name) {
        return [IO.File]::ReadAllText((Join-Path $root "saida-$Name\notas.json"),$utf8) | ConvertFrom-Json
    }
    [IO.File]::WriteAllText($manifest, (@{schemaVersion=1; scenes=$baseline} | ConvertTo-Json -Depth 6), $utf8)
    $band=[Drawing.Bitmap]::new((Join-Path $images 'igual.png'))
    $brush=[Drawing.Graphics]::FromImage($band)
    $brush.FillRectangle([Drawing.Brushes]::White,0,84,300,22)
    $brush.Dispose()
    $band.Save((Join-Path $images 'busca.png'),[Drawing.Imaging.ImageFormat]::Png)
    $band.Dispose()
    $before=Snapshot $images

    Expect (Run-Case @((Shot 'missoes_registro' 'jogo.png')) 'igual') 0 @('aprovado','relatorio\.html')
    $note=@(Notes 'igual')[0]
    Assert ($note.status -eq 'aprovado' -and $note.referenceVersion -eq '0.47.2' -and $note.ssim -eq 1 -and
        $note.mockup.ssim -lt $note.ssim -and $note.mockup.deltaE -gt 0) 'A distância do mockup mudou o veredito ou ficou ausente'
    Expect (Run-Case @((Shot 'missoes_registro' 'busca.png' 'busca.png')) 'regiao') 1 @('reprovado','Abaixo de 85: .*Busca')
    $note=@(Notes 'regiao')[0]
    Assert ($note.regionScores.Busca -lt 85 -and $note.mockup.ssim -eq 1) 'Falha regional do jogo ausente'
    Expect (Run-Case @((Shot 'missoes_registro' 'jogo.png' 'igual.png' 'druid' 85),
        (Shot 'missoes_registro' 'jogo.png' 'igual.png' 'horde'),
        (Shot 'sem_referencia' 'jogo.png' 'igual.png')) 'pendente') 0 @('aguardando aprovação')
    $pending = Notes 'pendente'
    Assert (@($pending | Where-Object status -eq 'aguardando aprovação').Count -eq 3) 'Pendência por cena, tema e tamanho'
    $crop=Shot 'teste_recorte' 'tela.png'
    $crop.rect=@{left=300;top=200;width=520;height=340}
    Expect (Run-Case @($crop) 'recorte') 0 @('aprovado')
    # 0.58.0: recorte de outro tamanho reprova por tamanho, sem medir; até 2 px de diferença é arredondamento.
    $bigger=Shot 'teste_recorte' 'tela.png'
    $bigger.rect=@{left=300;top=200;width=560;height=340}
    Expect (Run-Case @($bigger) 'tamanho') 1 @('reprovado','Tamanho diferente: print 560x340, referência 520x340')
    $note=@(Notes 'tamanho')[0]
    Assert ($note.status -eq 'reprovado' -and $null -eq $note.ssim -and $null -eq $note.prefix) 'Recorte de outro tamanho foi medido'
    $round=Shot 'teste_recorte' 'tela.png'
    $round.rect=@{left=300;top=200;width=521;height=338}
    Expect (Run-Case @($round) 'arredondamento') 0 @('aprovado')
    # 0.59.2: print e referência de escalas diferentes não são comparados. Referência sem escala (até a 0.59.1) vale 0,64.
    $scaled=Shot 'missoes_registro' 'jogo.png'
    $scaled.uiScale=0.6667
    Expect (Run-Case @($scaled) 'escala') 1 @('escala diferente','Escala diferente: print uiScale 0\.6667, referência uiScale 0\.64 \(referência sem escala registrada','Escala diferente: 1 par')
    $note=@(Notes 'escala')[0]
    Assert ($note.status -eq 'escala diferente' -and $null -eq $note.ssim -and $null -eq $note.prefix) 'Escala diferente foi medida'
    # 0.59.3: Escala da interface 100% contra referência sem campo (80%): escala diferente, sem medir.
    $nerd=Shot 'missoes_registro' 'jogo.png'
    $nerd.interfaceScale=100
    Expect (Run-Case @($nerd) 'escala-interface') 1 @('escala diferente','Escala da interface 100%, referência 80% \(referência sem escala registrada')
    Assert ($null -eq @(Notes 'escala-interface')[0].ssim) 'Escala da interface diferente foi medida'
    $noNerd=Shot 'missoes_registro' 'jogo.png'
    $noNerd.Remove('interfaceScale')
    Expect (Run-Case @($noNerd) 'sem-escala-interface') 1 @('escala diferente','sem Escala da interface registrada')
    $unknown=Shot 'missoes_registro' 'jogo.png'
    $unknown.Remove('uiScale')
    Expect (Run-Case @($unknown) 'sem-escala') 1 @('escala diferente','print sem escala registrada')
    $other=Shot 'teste_escala' 'jogo.png'
    $other.uiScale=0.75
    $scaledManifest=Join-Path $root 'aprovados-escala.json'
    [IO.File]::WriteAllText($scaledManifest, (@{schemaVersion=1; scenes=@(@{ scene='teste_escala'; theme='druid'; textSize=100; version='0.59.2'; file='igual.png'; uiScale=0.75; interfaceScale=80 })} | ConvertTo-Json -Depth 6), $utf8)
    $scaleInput=Join-Path $root 'escala-registrada.json'
    [IO.File]::WriteAllText($scaleInput, (@{screenWidth=520; screenHeight=340; shots=@($other)} | ConvertTo-Json -Depth 6), $utf8)
    Expect (Invoke-Tool @('-InputFile',$scaleInput,'-OutDir',(Join-Path $root 'saida-escala-registrada'),'-PairsFile',$pairs,
        '-ApprovedFile',$scaledManifest,'-ReferenceDir',$images,'-NoCapture')) 0 @('aprovado')
    Expect (Run-Case @((Shot 'missoes_registro' 'jogo.png' 'inexistente.png')) 'sem-mockup') 0 @('aprovado','Imagem ausente')
    $withoutMockup = Shot 'missoes_registro' 'jogo.png'
    $withoutMockup.Remove('mockupFile')
    Expect (Run-Case @($withoutMockup) 'sem-configuracao' (Join-Path $root 'sem-pairs.json')) 0 @('aprovado','Configuração do mockup')
    # 0.54.0: reaprovação listada sem apagar referência; a nota segue calculada contra a referência antiga.
    $again=Join-Path $root 'reaprovar.json'
    [IO.File]::WriteAllText($again, (@{schemaVersion=1; version='0.54.0'; reason='teste'; scenes=@('missoes_*')} | ConvertTo-Json -Depth 4), $utf8)
    $manifestBefore=[IO.File]::ReadAllText($manifest,$utf8)
    Expect (Invoke-Tool @('-ListReapproval','-ApprovedFile',$manifest,'-ReferenceDir',$images)) 0 @('REAPROVAR \(0\.54\.0\): 1 ','missoes_registro · tema druid · texto 100% \(aprovada na 0\.47\.2\)')
    Assert (-not ((Invoke-Tool @('-ListReapproval','-ApprovedFile',$manifest,'-ReferenceDir',$images)).Text -match 'teste_recorte')) 'Cena fora do padrão listada'
    Expect (Run-Case @((Shot 'missoes_registro' 'jogo.png')) 'reaprovacao') 0 @('reaprovar','Reaprove com Approve-NerdWowScene')
    $note=@(Notes 'reaprovacao')[0]
    Assert ($note.status -eq 'reaprovar' -and $note.ssim -eq 1 -and $note.referenceVersion -eq '0.47.2') 'Reaprovação sem nota ou com status errado'
    Assert ([IO.File]::ReadAllText($manifest,$utf8) -eq $manifestBefore) 'O registro de aprovados foi alterado'
    [IO.File]::WriteAllText($again, '{"schemaVersion":1,"version":"x"}', $utf8)
    Expect (Invoke-Tool @('-ListReapproval','-ApprovedFile',$manifest,'-ReferenceDir',$images)) 2 @('Lista de reaprovação inválida')
    [IO.File]::Delete($again)
    # 0.59.1: retomada. Uma comparação interrompida (progresso.json sem "concluída") com as mesmas entradas reaproveita
    # as notas já calculadas e calcula só o resto; com entradas diferentes, recomeça do zero com aviso.
    $twoShots=@((Shot 'missoes_registro' 'jogo.png'),(Shot 'teste_recorte' 'tela.png'))
    $twoShots[1].rect=@{left=300;top=200;width=520;height=340}
    Expect (Run-Case $twoShots 'retomar') 0 @('PAR 1 de 2: ','PAR 2 de 2: ','Distância do mockup: cena 2 de 2')
    $outResume=Join-Path $root 'saida-retomar'
    $progress=[IO.File]::ReadAllText((Join-Path $outResume 'progresso.json'),$utf8) | ConvertFrom-Json
    Assert ($progress.stage -eq 'concluída' -and $progress.fingerprint -match '^[0-9A-F]{64}$') 'Progresso sem conclusão ou sem impressão digital'
    $first=$progress.pairs[0]; $first.reason='MARCA-RETOMADA'; $first.mockup=$null
    $progress.pairs=@($first); $progress.stage='referência do jogo'; $progress.index=2
    [IO.File]::WriteAllText((Join-Path $outResume 'progresso.json'), ($progress | ConvertTo-Json -Depth 8), $utf8)
    $inputResume=Join-Path $root 'retomar.json'
    $resumeArgs=@('-InputFile',$inputResume,'-OutDir',$outResume,'-PairsFile',$pairs,'-ApprovedFile',$manifest,'-ReferenceDir',$images,'-NoCapture','-Resume')
    Expect (Invoke-Tool $resumeArgs) 0 @('RETOMADA: 1 de 2 cenas','Notas retomadas: 1; calculadas agora: 1','PAR 2 de 2: ')
    # ConvertFrom-Json do Windows PowerShell 5.1 entrega a lista como um objeto só: o pipeline a desenrola.
    $notes=@(Notes 'retomar' | ForEach-Object { $_ })
    Assert ($notes.Count -eq 2 -and $notes[0].reason -eq 'MARCA-RETOMADA' -and $notes[1].status -eq 'aprovado' -and
        $null -ne $notes[0].mockup) 'A retomada recalculou a nota já feita ou não completou o resto'
    # Entradas diferentes (outra lista de prints): recomeça, sem a nota marcada.
    $progress=[IO.File]::ReadAllText((Join-Path $outResume 'progresso.json'),$utf8) | ConvertFrom-Json
    $progress.stage='distância do mockup'
    [IO.File]::WriteAllText((Join-Path $outResume 'progresso.json'), ($progress | ConvertTo-Json -Depth 8), $utf8)
    [IO.File]::WriteAllText($inputResume, (@{screenWidth=520; screenHeight=340; shots=@($twoShots[1])} | ConvertTo-Json -Depth 6), $utf8)
    Expect (Invoke-Tool $resumeArgs) 0 @('RECOMEÇO: ','PAR 1 de 1: teste_recorte')
    Assert (-not ((@(Notes 'retomar' | ForEach-Object { $_ }) | ForEach-Object { $_.reason }) -contains 'MARCA-RETOMADA')) 'Recomeço aproveitou nota de outras entradas'
    $baseline[0].file='..\fora.png'
    [IO.File]::WriteAllText($manifest, (@{schemaVersion=1; scenes=$baseline} | ConvertTo-Json -Depth 6), $utf8)
    Expect (Run-Case @((Shot 'missoes_registro' 'jogo.png')) 'fora') 2 @('Referência fora da pasta')
    $checkpoint=Get-Content -LiteralPath (Join-Path $root 'saida-fora\progresso.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert ($checkpoint.pairs[0].status -eq 'erro' -and $checkpoint.pairs[0].reason -match 'fora da pasta') 'Erro e cena não persistidos'
    Assert ((Snapshot $images) -eq $before) 'As imagens foram alteradas'
    Write-Output "Comparador: $passed cenários aprovados."
} finally {
    $absolute=[IO.Path]::GetFullPath($root)
    $parent=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
    if ($absolute.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $absolute) -match '^NerdWow-compare-tests-[a-f0-9]{32}$' -and (Test-Path -LiteralPath $absolute)) {
        Remove-Item -LiteralPath $absolute -Recurse -Force
    }
}
