[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InputFile,
    [string]$OutDir,
    [string]$PairsFile,
    [string]$ExceptionsFile,
    [string]$CaptureScript,
    [switch]$NoCapture
)

# Compara cada print do autoteste com a imagem do mockup do mesmo estado (cena, tema, resolução) e grava um
# relatório HTML local lado a lado, com as diferenças destacadas. Chamado pelo Read-NerdWowSelfTest.ps1; pode
# rodar sozinho com um arquivo de entrada.
#
# Entrada (JSON): { "screenWidth": 3440, "screenHeight": 1440, "shots": [ { "scene", "theme", "textSize",
#   "variant", "file", "rect": { "left", "top", "width", "height" }, "mockupFile"?, "mockupRect"? } ] }
# Sem mockupFile, a imagem do mockup vem do Capture-NerdWowMockup.ps1 (cache em <OutDir>\mockup).
#
# Métrica (os dois recortes são reduzidos para a mesma grade, até 640 px de largura):
#   SSIM da luminância L* (janelas de 8 px, passo 4, C1 = (0,01·100)², C2 = (0,03·100)²): estrutura e contraste;
#   ΔE76 em CIELAB (sRGB, D65): média, percentil 95 e fração de pixels com ΔE > 10 (diferença de cor visível);
#   diferença de proporção entre os dois recortes.
# Limites de aprovação (calibração inicial, documentada em Dev/Ambiente-e-Validação.md):
#   SSIM ≥ 0,85; ΔE médio ≤ 6; pixels com ΔE > 10 ≤ 10 %; proporção com diferença ≤ 3 %.
# Resultado por par: aprovado, divergente (com ou sem exceção) ou sem par (com o motivo de pairs.json).
# Temas: só os de pairs.json "themes" são comparados (0.22.0: o Nerdistórias, único aprovado); os demais saem
# sem par com o motivo "themesPending".
# Exceções históricas: podem justificar diferenças de cor ou proporção fora das janelas da conta.
# SSIM abaixo de 0,85, inclusive em uma região, sempre reprova.
# Saída do processo: 0 sem divergência fora das exceções; 1 com divergência; 2 entrada inválida.
# Nada é gravado fora de OutDir (padrão %TEMP%\NerdWow-compare\<data>); prints e mockup são só lidos.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$utf8 = New-Object Text.UTF8Encoding($false)
if ([string]::IsNullOrWhiteSpace($PairsFile)) { $PairsFile = Join-Path $PSScriptRoot 'Compare\pairs.json' }
if ([string]::IsNullOrWhiteSpace($ExceptionsFile)) { $ExceptionsFile = Join-Path $PSScriptRoot 'Compare\exceptions.json' }
if ([string]::IsNullOrWhiteSpace($CaptureScript)) { $CaptureScript = Join-Path $PSScriptRoot 'Capture-NerdWowMockup.ps1' }
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $OutDir = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-compare\' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
}
foreach ($file in @($InputFile, $PairsFile, $ExceptionsFile)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Write-Output "COMPARAÇÃO: arquivo ausente '$file'."; exit 2 }
}
try {
    $data = [IO.File]::ReadAllText($InputFile, $utf8) | ConvertFrom-Json
    $pairs = [IO.File]::ReadAllText($PairsFile, $utf8) | ConvertFrom-Json
    $exceptions = @(([IO.File]::ReadAllText($ExceptionsFile, $utf8) | ConvertFrom-Json).exceptions)
} catch {
    Write-Output "COMPARAÇÃO: JSON inválido ($($_.Exception.Message))."
    exit 2
}
foreach ($rule in $exceptions) {
    $fields = @('motivo', 'scene', 'theme' | Where-Object { -not $rule.PSObject.Properties[$_] -or -not [string]$rule.PSObject.Properties[$_].Value })
    if ($fields.Count -gt 0) { Write-Output 'COMPARAÇÃO: exceção sem cena, tema ou motivo.'; exit 2 }
}
# Temas aprovados para a comparação (pairs.json, themes). Ausente = todos; um print de outro tema sai sem par.
$approved = if ($pairs.PSObject.Properties['themes']) { @($pairs.themes | ForEach-Object { [string]$_ }) } else { $null }
$pending = if ($pairs.PSObject.Properties['themesPending']) { [string]$pairs.themesPending } else { '' }
$Limits = [ordered]@{ ssim = 0.85; deltaE = 6.0; over = 0.10; aspect = 0.03 }

if (-not ('NerdWowImageCompare' -as [type])) {
    Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class NerdWowImageCompare {
    static Bitmap Load(string path) {
        using (var source = new Bitmap(path)) { return new Bitmap(source); }
    }
    static Rectangle Clamp(Bitmap image, int[] rect) {
        if (rect == null || rect.Length != 4 || rect[2] <= 0 || rect[3] <= 0) return new Rectangle(0, 0, image.Width, image.Height);
        int left = Math.Max(0, Math.Min(image.Width - 1, rect[0])), top = Math.Max(0, Math.Min(image.Height - 1, rect[1]));
        int right = Math.Max(left + 1, Math.Min(image.Width, rect[0] + rect[2])), bottom = Math.Max(top + 1, Math.Min(image.Height, rect[1] + rect[3]));
        return new Rectangle(left, top, right - left, bottom - top);
    }
    static Bitmap Resize(Bitmap image, Rectangle area, int width, int height) {
        var result = new Bitmap(width, height, PixelFormat.Format24bppRgb);
        using (var g = Graphics.FromImage(result)) {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.CompositingMode = CompositingMode.SourceCopy;
            using (var wrap = new ImageAttributes()) {
                wrap.SetWrapMode(WrapMode.TileFlipXY);
                g.DrawImage(image, new Rectangle(0, 0, width, height), area.X, area.Y, area.Width, area.Height, GraphicsUnit.Pixel, wrap);
            }
        }
        return result;
    }
    static byte[] Bytes(Bitmap image, out int stride) {
        var data = image.LockBits(new Rectangle(0, 0, image.Width, image.Height), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        stride = data.Stride;
        var buffer = new byte[stride * image.Height];
        Marshal.Copy(data.Scan0, buffer, 0, buffer.Length);
        image.UnlockBits(data);
        return buffer;
    }
    static double Linear(double c) { c /= 255.0; return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4); }
    static double F(double t) { return t > 0.008856 ? Math.Pow(t, 1.0 / 3.0) : 7.787 * t + 16.0 / 116.0; }
    // sRGB (BGR na memória) → CIELAB D65.
    static void Lab(byte b, byte g, byte r, out double L, out double A, out double B) {
        double R = Linear(r), G = Linear(g), Bl = Linear(b);
        double x = (0.4124 * R + 0.3576 * G + 0.1805 * Bl) / 0.95047;
        double y = 0.2126 * R + 0.7152 * G + 0.0722 * Bl;
        double z = (0.0193 * R + 0.1192 * G + 0.9505 * Bl) / 1.08883;
        double fx = F(x), fy = F(y), fz = F(z);
        L = 116.0 * fy - 16.0; A = 500.0 * (fx - fy); B = 200.0 * (fy - fz);
    }
    // Devolve { ssim, deltaE médio, deltaE p95, fração ΔE>10, diferença de proporção, largura, altura }.
    public static double[] Compare(string gamePath, int[] gameRect, string mockupPath, int[] mockupRect, string outPrefix) {
        using (var game = Load(gamePath))
        using (var mockup = Load(mockupPath)) {
            var ga = Clamp(game, gameRect); var ma = Clamp(mockup, mockupRect);
            int width = Math.Min(640, ga.Width);
            int height = Math.Max(8, (int)Math.Round((double)ga.Height * width / ga.Width));
            width = Math.Max(8, width);
            double aspect = Math.Abs(((double)ga.Width / ga.Height) / ((double)ma.Width / ma.Height) - 1.0);
            using (var a = Resize(game, ga, width, height))
            using (var b = Resize(mockup, ma, width, height))
            using (var diff = new Bitmap(width, height, PixelFormat.Format24bppRgb)) {
                int sa, sb;
                byte[] pa = Bytes(a, out sa), pb = Bytes(b, out sb);
                var la = new double[width * height]; var lb = new double[width * height];
                var de = new double[width * height];
                int over = 0; double sum = 0;
                var data = diff.LockBits(new Rectangle(0, 0, width, height), ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
                var outBytes = new byte[data.Stride * height];
                for (int y = 0; y < height; y++) {
                    for (int x = 0; x < width; x++) {
                        int ia = y * sa + x * 3, ib = y * sb + x * 3, k = y * width + x;
                        double L1, A1, B1, L2, A2, B2;
                        Lab(pa[ia], pa[ia + 1], pa[ia + 2], out L1, out A1, out B1);
                        Lab(pb[ib], pb[ib + 1], pb[ib + 2], out L2, out A2, out B2);
                        la[k] = L1; lb[k] = L2;
                        double d = Math.Sqrt((L1 - L2) * (L1 - L2) + (A1 - A2) * (A1 - A2) + (B1 - B2) * (B1 - B2));
                        de[k] = d; sum += d; if (d > 10) over++;
                        // Mapa: o print em cinza escuro; a diferença em vermelho, mais forte quanto maior o ΔE.
                        double gray = L1 / 100.0 * 90.0; double t = Math.Min(1.0, d / 30.0);
                        int o = y * data.Stride + x * 3;
                        outBytes[o] = (byte)(gray * (1 - t)); outBytes[o + 1] = (byte)(gray * (1 - t) + 40 * t * (d > 10 ? 0 : 1));
                        outBytes[o + 2] = (byte)Math.Min(255, gray * (1 - t) + 255 * t);
                    }
                }
                Marshal.Copy(outBytes, 0, data.Scan0, outBytes.Length);
                diff.UnlockBits(data);
                // SSIM em janelas de 8 px com passo 4, sobre L* (0..100).
                double c1 = Math.Pow(0.01 * 100, 2), c2 = Math.Pow(0.03 * 100, 2), total = 0; int windows = 0;
                var score = new double[6]; var samples = new int[6];
                int size = Math.Min(8, Math.Min(width, height));
                for (int y = 0; y + size <= height; y += 4) {
                    for (int x = 0; x + size <= width; x += 4) {
                        double ma1 = 0, mb1 = 0;
                        for (int j = 0; j < size; j++) for (int i = 0; i < size; i++) { int k = (y + j) * width + x + i; ma1 += la[k]; mb1 += lb[k]; }
                        int n = size * size; ma1 /= n; mb1 /= n;
                        double va = 0, vb = 0, cov = 0;
                        for (int j = 0; j < size; j++) for (int i = 0; i < size; i++) {
                            int k = (y + j) * width + x + i; double da = la[k] - ma1, db = lb[k] - mb1;
                            va += da * da; vb += db * db; cov += da * db;
                        }
                        va /= n - 1; vb /= n - 1; cov /= n - 1;
                        double local = ((2 * ma1 * mb1 + c1) * (2 * cov + c2)) / ((ma1 * ma1 + mb1 * mb1 + c1) * (va + vb + c2));
                        double ry = (y + size * .5) / height;
                        int zone = ry < .15 ? 0 : ry < .24 ? 1 : ry < .32 ? 2 : ry < .41 ? 3 : x < width*.44 ? 4 : 5;
                        score[zone] += local; samples[zone]++;
                        total += local;
                        windows++;
                    }
                }
                var sorted = (double[])de.Clone(); Array.Sort(sorted);
                double p95 = sorted[Math.Min(sorted.Length - 1, (int)Math.Floor(sorted.Length * 0.95))];
                a.Save(outPrefix + "-jogo.png", ImageFormat.Png);
                b.Save(outPrefix + "-mockup.png", ImageFormat.Png);
                diff.Save(outPrefix + "-diferenca.png", ImageFormat.Png);
                for(int i=0;i<6;i++) score[i] = samples[i]==0 ? 0 : score[i]/samples[i];
                return new double[] { windows > 0 ? total / windows : 0, sum / de.Length, p95, (double)over / de.Length, aspect, width, height, score[0], score[1], score[2], score[3], score[4], score[5] };
            }
        }
    }
}
'@
}

function Test-Pattern([string]$Pattern, [string]$Value) {
    if ($Pattern -eq '*') { return $true }
    if ($Pattern.EndsWith('*')) { return $Value.StartsWith($Pattern.Substring(0, $Pattern.Length - 1), [StringComparison]::Ordinal) }
    return $Pattern -eq $Value
}
function Find-Exception([string]$Scene, [string]$Theme) {
    foreach ($rule in $exceptions) { if ((Test-Pattern $rule.scene $Scene) -and (Test-Pattern $rule.theme $Theme)) { return $rule } }
    return $null
}
function Get-Prop($Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    $p = $Object.PSObject.Properties[$Name]
    if ($p) { return $p.Value } else { return $null }
}
function Get-RectArray($Rect) {
    if ($null -eq $Rect) { return $null }
    return [int[]]@([int](Get-Prop $Rect 'left'), [int](Get-Prop $Rect 'top'), [int](Get-Prop $Rect 'width'), [int](Get-Prop $Rect 'height'))
}
$fmt = [Globalization.CultureInfo]::InvariantCulture
function Format-Num([double]$Value, [string]$Format = '0.000') { return $Value.ToString($Format, $fmt) }

New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$mockupDir = Join-Path $OutDir 'mockup'
$screenW = [int](Get-Prop $data 'screenWidth'); $screenH = [int](Get-Prop $data 'screenHeight')
$results = New-Object System.Collections.Generic.List[object]
$index = 0
foreach ($shot in @(Get-Prop $data 'shots')) {
    $index++
    $scene = [string](Get-Prop $shot 'scene'); $theme = [string](Get-Prop $shot 'theme'); $size = Get-Prop $shot 'textSize'
    $label = "$scene · tema $theme" + $(if ($null -ne $size) { " · texto $size%" } else { '' })
    $gameFile = [string](Get-Prop $shot 'file')
    $printName = if ($gameFile) { Split-Path -Leaf $gameFile } else { $null }
    $stamp = if ($printName -match '^WoWScrnShot_(\d{6}_\d{6})') { $Matches[1] } else { $null }
    $entry = [ordered]@{ label = $label; scene = $scene; theme = $theme; textSize = $size; print = $printName; stamp = $stamp;
        requestedStamp = Get-Prop $shot 'stamp'; verdict = ''; reason = ''; metrics = $null; prefix = $null; ssim = $null; deltaE = $null; regionScores = $null }
    $account = $scene -match '^(missoes_|economia_|colecoes_|itens_conta|organizador_)'
    $entry.regions = ''
    $m = $null
    $pair = $pairs.pairs.PSObject.Properties[$scene]
    if ($null -eq $pair) {
        $why = $pairs.withoutPair.PSObject.Properties[$scene]
        $entry.verdict = 'sem par'; $entry.reason = $(if ($why) { [string]$why.Value } else { 'cena sem par em pairs.json' })
    } elseif ($null -ne $approved -and $approved -notcontains $theme) {
        $entry.verdict = 'sem par'; $entry.reason = $(if ($pending) { $pending } else { 'tema fora da lista themes de pairs.json' })
    } elseif (-not $gameFile -or -not (Test-Path -LiteralPath $gameFile -PathType Leaf)) {
        $entry.verdict = 'sem par'; $entry.reason = 'print do jogo não encontrado'
    } elseif ($gameFile -match '\.tga$') {
        $entry.verdict = 'sem par'; $entry.reason = 'print em TGA: configure o jogo para JPG (screenshotFormat jpg)'
    } else {
        $mockupFile = [string](Get-Prop $shot 'mockupFile'); $mockupRect = Get-RectArray (Get-Prop $shot 'mockupRect')
        if (-not $mockupFile) {
            $width = if ($screenW -gt 0) { $screenW } else { 1920 }; $height = if ($screenH -gt 0) { $screenH } else { 1080 }
            $name = "mockup-$scene-$theme-${width}x$height"
            $mockupFile = Join-Path $mockupDir "$name.png"
            if (-not (Test-Path -LiteralPath $mockupFile) -and -not $NoCapture) {
                $null = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $CaptureScript -Scene $scene -Theme $theme -Width $width -Height $height -OutDir $mockupDir -PairsFile $PairsFile 2>&1
            }
            $meta = Join-Path $mockupDir "$name.json"
            if (Test-Path -LiteralPath $meta) { $mockupRect = Get-RectArray ((Get-Prop ([IO.File]::ReadAllText($meta, $utf8) | ConvertFrom-Json) 'rect')) }
        }
        if (-not (Test-Path -LiteralPath $mockupFile -PathType Leaf)) {
            $entry.verdict = 'sem par'; $entry.reason = 'imagem do mockup indisponível (navegador ou página ausente)'
        } else {
            $prefix = Join-Path $OutDir ('par{0:D2}' -f $index)
            $m = $null
            try { $m = [NerdWowImageCompare]::Compare($gameFile, (Get-RectArray (Get-Prop $shot 'rect')), $mockupFile, $mockupRect, $prefix) }
            catch {
                $why = if ($_.Exception.InnerException) { $_.Exception.InnerException.Message } else { $_.Exception.Message }
                $entry.verdict = 'sem par'; $entry.reason = 'imagem ilegível: ' + $why
            }
        }
        if ($null -ne $m) {
            $entry.metrics = $m; $entry.prefix = Split-Path -Leaf $prefix
            $entry.ssim = $m[0]; $entry.deltaE = $m[1]
            $failed = @()
            $ssimFailed = $m[0] -lt $Limits.ssim
            if ($ssimFailed) { $failed += "SSIM $(Format-Num $m[0]) < $(Format-Num $Limits.ssim '0.00')" }
            if ($m[1] -gt $Limits.deltaE) { $failed += "ΔE médio $(Format-Num $m[1] '0.0') > $(Format-Num $Limits.deltaE '0.0')" }
            if ($m[3] -gt $Limits.over) { $failed += "ΔE>10 em $(Format-Num ($m[3]*100) '0.0')% > $(Format-Num ($Limits.over*100) '0')%" }
            if ($m[4] -gt $Limits.aspect) { $failed += "proporção difere $(Format-Num ($m[4]*100) '0.0')%" }
            if ($account) {
                $names = 'Cabeçalho','Abas','Busca','Chips','Linhas','Detalhes'
                $entry.regionScores = [ordered]@{}
                $notes = foreach ($i in 0..5) {
                    $score = $m[7+$i]
                    $entry.regionScores[$names[$i]] = $score * 100
                    if ($score -lt $Limits.ssim) { $ssimFailed = $true; $failed += "$($names[$i]) abaixo de 85" }
                    "$($names[$i]) $(Format-Num ($score*100) '0.0')"
                }
                $entry.regions = $notes -join ' · '
            } else { $entry.regions = "Janela inteira $(Format-Num ($m[0]*100) '0.0')"; $entry.regionScores = @{ 'Janela inteira' = $m[0]*100 } }
            if ($failed.Count -eq 0) { $entry.verdict = 'aprovado' }
            else {
                $rule = if ($account -or $ssimFailed) { $null } else { Find-Exception $scene $theme }
                $entry.verdict = if ($rule) { 'divergente (exceção)' } else { 'divergente' }
                $entry.reason = ($failed -join '; ') + $(if ($rule) { ' — exceção: ' + $rule.motivo } else { '' })
            }
        }
    }
    if (($account -or ($null -ne $pair -and $gameFile -and (Test-Path -LiteralPath $gameFile -PathType Leaf))) -and
        $entry.verdict -eq 'sem par' -and ($null -eq $approved -or $approved -contains $theme)) {
        $entry.verdict = 'divergente'
        $entry.reason = 'Par obrigatório ausente · ' + $entry.reason
    }
    $entry.status = switch ($entry.verdict) { 'aprovado' { 'aprovado' } 'divergente' { 'reprovado' } 'divergente (exceção)' { 'com exceção' } default { 'sem par' } }
    $results.Add([pscustomobject]$entry)
}

# Relatório HTML: jogo, mockup e mapa de diferença lado a lado.
function ConvertTo-HtmlText([string]$Text) { return [Net.WebUtility]::HtmlEncode($Text) }
$rows = foreach ($r in $results) {
    $class = switch -Wildcard ($r.verdict) { 'aprovado' { 'ok' } 'divergente (exceção)' { 'exc' } 'divergente' { 'bad' } default { 'none' } }
    $metrics = if ($r.metrics) { "SSIM $(Format-Num $r.metrics[0]) · ΔE médio $(Format-Num $r.metrics[1] '0.0') · ΔE p95 $(Format-Num $r.metrics[2] '0.0') · ΔE&gt;10 $(Format-Num ($r.metrics[3]*100) '0.0')% · proporção $(Format-Num ($r.metrics[4]*100) '0.0')%" } else { '' }
    $images = if ($r.prefix) { "<div class=imgs><figure><img src='$($r.prefix)-jogo.png'><figcaption>Jogo</figcaption></figure><figure><img src='$($r.prefix)-mockup.png'><figcaption>Mockup</figcaption></figure><figure><img src='$($r.prefix)-diferenca.png'><figcaption>Diferença (vermelho = ΔE alto)</figcaption></figure></div>" } else { '' }
    $verdict = if ($r.verdict -eq 'divergente') { 'REPROVADO · ' + $r.verdict } else { $r.verdict }
    "<section class='$class'><h2>$(ConvertTo-HtmlText $r.label) — <b>$(ConvertTo-HtmlText $verdict)</b></h2><p>$metrics</p><p>$($r.regions)</p><p>$(ConvertTo-HtmlText $r.reason)</p>$images</section>"
}
$counts = $results | Group-Object verdict | ForEach-Object { "$($_.Name): $($_.Count)" }
$html = @"
<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8"><title>NerdWow · prints × mockup</title>
<style>body{font-family:"Noto Sans",Segoe UI,sans-serif;background:#14110d;color:#eadcc0;margin:24px}h1{font-size:20px}
section{border-left:6px solid #777;background:#1d1812;margin:14px 0;padding:10px 16px}section.ok{border-color:#4caf50}section.bad{border-color:#e53935}
section.exc{border-color:#f0a020}h2{font-size:16px;margin:4px 0}p{margin:4px 0;font-size:13px}.imgs{display:grid;gap:10px;grid-template-columns:repeat(3,minmax(0,1fr))}
figure{margin:0}img{max-width:560px;width:100%;border:1px solid #444}figcaption{font-size:12px;opacity:.8}</style></head><body>
<h1>NerdWow · prints do autoteste × mockup</h1>
<p>Limites: SSIM ≥ $(Format-Num $Limits.ssim '0.00'); ΔE médio ≤ $(Format-Num $Limits.deltaE '0.0'); pixels com ΔE &gt; 10 ≤ $(Format-Num ($Limits.over*100) '0')%; proporção ≤ $(Format-Num ($Limits.aspect*100) '0')%.
$(ConvertTo-HtmlText ([string]$pairs.notReproduced))</p><p>$(ConvertTo-HtmlText ($counts -join ' · '))</p>
$($rows -join "`n")
</body></html>
"@
[IO.File]::WriteAllText((Join-Path $OutDir 'notas.json'),(ConvertTo-Json -InputObject $results.ToArray() -Depth 5),$utf8)
$report = Join-Path $OutDir 'relatorio.html'
[IO.File]::WriteAllText($report, $html, $utf8)

$divergent = 0
foreach ($r in $results) {
    $metrics = if ($r.metrics) { " (SSIM $(Format-Num $r.metrics[0] '0.00'), ΔE $(Format-Num $r.metrics[1] '0.0'))" } else { '' }
    $regions = if ($r.regions) { ' · ' + $r.regions } else { '' }
    $verdict = if ($r.verdict -eq 'divergente') { ' · REPROVADO' } else { '' }
    Write-Output ("  PAR: {0} → {1}{2}{3}{4}{5}" -f $r.label, $r.verdict, $metrics, $regions, $verdict, $(if ($r.reason) { ' · ' + $r.reason } else { '' }))
    if ($r.verdict -eq 'divergente') { $divergent++ }
}
Write-Output "  Relatório: $report"
if ($divergent -gt 0) { exit 1 }
exit 0
