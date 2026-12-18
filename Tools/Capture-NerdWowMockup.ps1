[CmdletBinding()]
param(
    [string[]]$Scene,
    [string[]]$Theme,
    [int]$Width = 1920,
    [int]$Height = 1080,
    [string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) 'NerdWow-mockup'),
    [string]$PairsFile,
    [string]$MockupFolder,
    [string]$Browser
)

# Imagens do mockup para comparar com os prints do autoteste. Cada imagem reproduz o estado da cena do
# jogo: a página do par (Tools/Compare/pairs.json, aberta com ?page=), o tema (gravado no localStorage
# nerdwow.base.v1 antes do nerdwow.js, como o próprio mockup grava) e a resolução da tela do jogo (janela
# do navegador do mesmo tamanho, escala 1). O Tamanho do texto não é reproduzível: o controle da Tela 2
# não tem efeito no mockup.
# Usa o Edge ou o Chrome sem janela (--headless). O mockup não é alterado: uma cópia temporária recebe
# <base> para os recursos relativos e dois scripts curtos (tema antes do mockup; medida da janela depois).
# Efeitos animados ficam desligados (fx, pó de fada, rastro, brilho e prefers-reduced-motion) para a
# imagem não depender do instante da captura.
# Saída, por cena, tema e tamanho: mockup-<cena>-<tema>-<L>x<A>.png e .json com a página, o seletor e o
# retângulo da janela (section.cw) em pixels da imagem.
# Saída do processo: 0 com ao menos uma imagem; 1 nenhuma; 2 navegador, pares ou mockup ausentes.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# No Windows PowerShell 5.1, $PSScriptRoot ainda está vazio nos padrões do param().
if ([string]::IsNullOrWhiteSpace($PairsFile)) { $PairsFile = Join-Path $PSScriptRoot 'Compare\pairs.json' }
if (-not (Test-Path -LiteralPath $PairsFile -PathType Leaf)) { Write-Output "Pares não encontrados: '$PairsFile'."; exit 2 }
$pairs = [IO.File]::ReadAllText($PairsFile, (New-Object Text.UTF8Encoding($false))) | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace($MockupFolder)) {
    $MockupFolder = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $PairsFile) $pairs.mockupFolder))
}
$known = @($pairs.pairs.PSObject.Properties | ForEach-Object { $_.Name })
# Com powershell.exe -File, uma lista chega como um texto só: "a,b".
$Scene = @($Scene | ForEach-Object { [string]$_ -split ',' } | Where-Object { $_ })
$Theme = @($Theme | ForEach-Object { [string]$_ -split ',' } | Where-Object { $_ })
# Sem -Theme: os temas aprovados para a comparação (pairs.json, themes; 0.22.0: só o Nerdistórias).
if ($Theme.Count -eq 0) {
    $Theme = if ($pairs.PSObject.Properties['themes']) { @($pairs.themes | ForEach-Object { [string]$_ }) } else { @('nerdistorias') }
}
if (-not $Scene -or $Scene.Count -eq 0) { $Scene = $known }
if ($Width -lt 320 -or $Height -lt 240 -or $Width -gt 16384 -or $Height -gt 16384) { Write-Output "Tamanho fora do intervalo: ${Width}x${Height}."; exit 2 }

if ([string]::IsNullOrWhiteSpace($Browser)) {
    $candidates = @(
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'))
    $Browser = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
}
if (-not $Browser) { Write-Output 'Nenhum navegador com captura por linha de comando (Chrome ou Edge) foi encontrado.'; exit 2 }

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$work = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-mockup-work-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work -Force | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)
$selector = [string]$pairs.window

# Cópia da página com o tema já gravado e a medida da janela num atributo do <html>.
# 0.23.0: cada par pode trazer o próprio seletor ("selector", padrão: window) e um elemento para clicar antes da
# medida ("click": abre o menu do jogo ou a janela Sobre da Tela 1, como o jogador faria).
# 0.24.0: "script" (opcional) roda antes do clique, com a página carregada: dispara as notificações de exemplo do próprio
# mockup (window.nwNtfSim), como o autoteste dispara as amostras no jogo. É texto do pairs.json do repositório.
function New-Page([string]$PageFile, [string]$ThemeKey, [string]$Selector, [string]$Click, [string]$Script) {
    $source = [IO.File]::ReadAllText($PageFile, $utf8)
    $base = ([Uri]((Split-Path -Parent $PageFile).TrimEnd('\') + '\')).AbsoluteUri
    $state = '{"idv":"nerdistorias","theme":"' + $ThemeKey + '","fx":"off","fxFairy":"off","fxTrail":"off","fxSweep":"off"}'
    $head = '<head><base href="' + $base + '"><script>try{localStorage.setItem("nerdwow.base.v1",' +
        (ConvertTo-Json $state) + ')}catch(e){}</script>'
    $measure = @"
<script>
addEventListener('load',function(){
  setTimeout(function(){ try{ $Script }catch(e){} },150);
  setTimeout(function(){ var c='$Click'&&document.querySelector('$Click'); if(c) c.click(); },300);
  setTimeout(function(){
    var el=document.querySelector('$Selector'), r=el&&el.getBoundingClientRect(), d=window.devicePixelRatio||1;
    var shown=el&&getComputedStyle(el).display!=='none'&&r.width>0&&r.height>0;
    document.documentElement.setAttribute('data-nw-rect',shown?JSON.stringify({left:Math.round(r.left*d),top:Math.round(r.top*d),
      width:Math.round(r.width*d),height:Math.round(r.height*d)}):'none');
    document.documentElement.setAttribute('data-nw-theme',(document.querySelector('[data-theme]')||{dataset:{}}).dataset.theme||'');
  },800);
});
</script>
"@
    $page = [regex]::Replace($source, '(?i)<head>', $head, 1)
    $at = $page.LastIndexOf('</body>', [StringComparison]::OrdinalIgnoreCase)
    if ($at -lt 0) { $page += $measure } else { $page = $page.Substring(0, $at) + $measure + $page.Substring($at) }
    $file = Join-Path $work ('pagina-' + [guid]::NewGuid().ToString('N') + '.html')
    [IO.File]::WriteAllText($file, $page, $utf8)
    return $file
}

# Os processos filhos do navegador herdam a saída: a leitura é assíncrona e tem prazo próprio.
function Invoke-Browser([string[]]$Arguments, [string]$Output) {
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $Browser
    $info.Arguments = (@($Arguments | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' ')
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = $utf8
    $process = [Diagnostics.Process]::Start($info)
    $reading = $process.StandardOutput.ReadToEndAsync()
    $errors = $process.StandardError.ReadToEndAsync()
    try {
        if (-not $process.WaitForExit(30000)) {
            $process.Kill()
            throw 'O navegador excedeu 30 s para concluir a captura.'
        }
        if (-not $reading.Wait(5000) -or -not $errors.Wait(5000)) { throw 'O navegador não fechou os canais de saída.' }
        if ($process.ExitCode -ne 0) { throw "O navegador saiu com código $($process.ExitCode): $($errors.Result)" }
        [IO.File]::WriteAllText($Output, $reading.Result, $utf8)
    } finally { $process.Dispose() }
}

$made = 0
try {
    foreach ($sceneName in $Scene) {
        $pair = $pairs.pairs.PSObject.Properties[$sceneName]
        if ($null -eq $pair) {
            $why = $pairs.withoutPair.PSObject.Properties[$sceneName]
            Write-Output ("{0} → sem par{1}" -f $sceneName, $(if ($why) { ': ' + $why.Value } else { ' (cena desconhecida)' }))
            continue
        }
        $pageFile = Join-Path $MockupFolder $pair.Value.page
        if (-not (Test-Path -LiteralPath $pageFile -PathType Leaf)) { Write-Output "Página do mockup não encontrada: '$pageFile'."; exit 2 }
        foreach ($themeKey in $Theme) {
            if ($themeKey -notmatch '^[a-z]{2,16}$') { Write-Output "$sceneName/$themeKey → tema inválido."; continue }
            $pairSelector = if ($pair.Value.PSObject.Properties['selector']) { [string]$pair.Value.selector } else { $selector }
            $pairClick = if ($pair.Value.PSObject.Properties['click']) { [string]$pair.Value.click } else { '' }
            $pairScript = if ($pair.Value.PSObject.Properties['script']) { [string]$pair.Value.script } else { '' }
            $page = New-Page $pageFile $themeKey $pairSelector $pairClick $pairScript
            $url = ([Uri]$page).AbsoluteUri + '?page=' + [Uri]::EscapeDataString([string]$pair.Value.query)
            $name = "mockup-$sceneName-$themeKey-${Width}x$Height"
            $target = Join-Path $OutDir "$name.png"
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
            $common = @('--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run', '--no-default-browser-check',
                '--force-prefers-reduced-motion', '--force-device-scale-factor=1', '--allow-file-access-from-files',
                "--window-size=$Width,$Height", '--virtual-time-budget=6000')
            $dom = Join-Path $work "$name.dom.html"
            try { Invoke-Browser ($common + @("--user-data-dir=$(Join-Path $work ('perfil-' + [guid]::NewGuid().ToString('N')))", '--dump-dom', $url)) $dom }
            catch { Write-Output "$sceneName/$themeKey · medir recorte: $($_.Exception.Message)"; continue }
            $rect = $null; $applied = ''
            if (Test-Path -LiteralPath $dom) {
                $text = [IO.File]::ReadAllText($dom, $utf8)
                $m = [regex]::Match($text, 'data-nw-rect="(?<r>[^"]*)"')
                if ($m.Success -and $m.Groups['r'].Value -ne 'none') { $rect = [Net.WebUtility]::HtmlDecode($m.Groups['r'].Value) | ConvertFrom-Json }
                $t = [regex]::Match($text, 'data-nw-theme="(?<t>[^"]*)"'); if ($t.Success) { $applied = $t.Groups['t'].Value }
            }
            try { Invoke-Browser ($common + @("--user-data-dir=$(Join-Path $work ('perfil-' + [guid]::NewGuid().ToString('N')))", "--screenshot=$target", $url)) (Join-Path $work "$name.out.txt") }
            catch { Write-Output "$sceneName/$themeKey · gravar imagem: $($_.Exception.Message)"; continue }
            if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { Write-Output "$sceneName/$themeKey → o navegador não gravou a imagem."; continue }
            $meta = [ordered]@{ scene = $sceneName; theme = $themeKey; appliedTheme = $applied; page = $pair.Value.page; query = $pair.Value.query
                selector = $pairSelector; click = $pairClick; width = $Width; height = $Height; rect = $rect; textSize = 'não reproduzível'; capturedAt = (Get-Date).ToString('s') }
            [IO.File]::WriteAllText((Join-Path $OutDir "$name.json"), (ConvertTo-Json $meta -Depth 4), $utf8)
            $made++
            $note = if ($null -eq $rect) { ' (janela não medida: o par usa a imagem inteira)' } elseif ($applied -ne $themeKey) { " (tema aplicado: '$applied')" } else { '' }
            Write-Output "$sceneName/$themeKey → $target$note"
        }
    }
} finally {
    $absolute = [IO.Path]::GetFullPath($work)
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if ($absolute.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $absolute) -match '^NerdWow-mockup-work-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $absolute -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Write-Output "$made imagens em '$OutDir' (navegador: $Browser)."
if ($made -eq 0) { exit 1 }
exit 0
