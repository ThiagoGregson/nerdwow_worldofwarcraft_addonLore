[CmdletBinding()]
param(
    [string]$Mockup,
    [string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) 'NerdWow-mockup'),
    [string]$Browser,
    [int]$Width = 1920,
    [int]$Height = 1080
)

# Imagens do livro de Configurações e do modo de edição do mockup (Identidade/interface.html) em cada
# tema, a 1920×1080, para comparar lado a lado com os prints do autoteste (/nerdwow autoteste).
# Usa o Edge ou o Chrome sem janela (--headless --screenshot). O mockup não é alterado: uma cópia
# temporária recebe <base> para os recursos relativos e um script curto que escolhe o tema, rola até o
# livro ou liga o modo de edição. A cópia e o perfil temporário do navegador são apagados no fim.
# O mockup tem cinco temas; Quel'Thalas não existe nele (Temas.md) e é informado como ausente.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# No Windows PowerShell 5.1, $PSScriptRoot ainda está vazio nos padrões do param().
if ([string]::IsNullOrWhiteSpace($Mockup)) {
    $Mockup = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'Identidade\interface.html'
}
$themes = [ordered]@{ neutral = 'pergaminho'; druid = 'druida'; hunter = 'cacador'; horde = 'horda'; alliance = 'alianca'; quelthalas = $null }

if ([string]::IsNullOrWhiteSpace($Browser)) {
    $candidates = @(
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft\Edge\Application\msedge.exe'),
        (Join-Path $env:ProgramFiles 'Google\Chrome\Application\chrome.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Google\Chrome\Application\chrome.exe'))
    $Browser = $candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
}
if (-not $Browser) { Write-Output 'Nenhum navegador com captura por linha de comando (Edge ou Chrome) foi encontrado.'; exit 2 }
if (-not (Test-Path -LiteralPath $Mockup -PathType Leaf)) { Write-Output "Mockup não encontrado: '$Mockup'."; exit 2 }

$mockupItem = Get-Item -LiteralPath $Mockup
$source = [IO.File]::ReadAllText($mockupItem.FullName, (New-Object Text.UTF8Encoding($false)))
$base = ([Uri]($mockupItem.DirectoryName.TrimEnd('\') + '\')).AbsoluteUri
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$work = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-mockup-work-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work -Force | Out-Null

# Script injetado no fim do <body>: tema pela própria tela do mockup (o observador sincroniza o livro).
# A peça da cena fica fixa no centro da janela, sobre o resto da página; na cena "edicao", o clique no
# botão Modo de edição (#cfgEdit) liga o mesmo modo do mockup.
function New-Page([string]$Theme, [string]$Scene) {
    $script = @"
<style>html{scroll-behavior:auto!important}
.nw-shot{position:fixed!important;left:50%!important;top:50%!important;transform:translate(-50%,-50%)!important;z-index:2147483646!important;margin:0!important}
.nw-veil{position:fixed;inset:0;background:#07100b;z-index:2147483645}</style>
<script>
addEventListener('load',function(){
  var screenEl=document.querySelector('.screen');
  if(screenEl) screenEl.dataset.theme='$Theme';
  var target='$Scene'==='edicao'?screenEl:document.getElementById('cfg');
  if('$Scene'==='edicao'){var edit=document.getElementById('cfgEdit'); if(edit) edit.click();}
  setTimeout(function(){
    window.scrollTo(0,0);
    var veil=document.createElement('div'); veil.className='nw-veil'; document.body.appendChild(veil);
    if(target) target.classList.add('nw-shot');
  },600);
});
</script>
"@
    $page = $source -replace '(?i)<head>', ('<head><base href="' + $base + '">')
    $at = $page.LastIndexOf('</body>', [StringComparison]::OrdinalIgnoreCase)
    if ($at -lt 0) { $page += $script } else { $page = $page.Substring(0, $at) + $script + $page.Substring($at) }
    $file = Join-Path $work "$Theme-$Scene.html"
    [IO.File]::WriteAllText($file, $page, (New-Object Text.UTF8Encoding($false)))
    return $file
}

$made = 0
try {
    foreach ($key in $themes.Keys) {
        $value = $themes[$key]
        if (-not $value) { Write-Output "$key → ausente no mockup (sem tema equivalente)."; continue }
        foreach ($scene in 'livro', 'edicao') {
            $page = New-Page $value $scene
            $target = Join-Path $OutDir "mockup-$scene-$key.png"
            $profile = Join-Path $work ('perfil-' + [guid]::NewGuid().ToString('N'))
            $arguments = @('--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run', '--no-default-browser-check',
                '--allow-file-access-from-files', "--user-data-dir=$profile", "--window-size=$Width,$Height",
                '--virtual-time-budget=5000', "--screenshot=$target", ([Uri]$page).AbsoluteUri)
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
            $process = Start-Process -FilePath $Browser -ArgumentList $arguments -PassThru -WindowStyle Hidden
            if (-not $process.WaitForExit(60000)) { $process.Kill(); Write-Output "$key/$scene → o navegador não respondeu em 60 s."; continue }
            if (Test-Path -LiteralPath $target -PathType Leaf) { $made++; Write-Output "$key/$scene → $target" }
            else { Write-Output "$key/$scene → o navegador não gravou a imagem." }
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
