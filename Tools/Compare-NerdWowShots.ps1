[CmdletBinding()]
param(
    [string]$InputFile,
    [string]$OutDir,
    [string]$PairsFile,
    [string]$ApprovedFile,
    [string]$ReferenceDir,
    [string]$CaptureScript,
    [switch]$NoCapture,
    # 0.54.0: lista de cenas aprovadas que uma versão mudou de propósito (Compare\reaprovar.json, ao lado do registro).
    [string]$ReapprovalFile,
    # Só lista as cenas aprovadas que precisam ser reaprovadas, sem comparar nada nem apagar referência.
    [switch]$ListReapproval,
    # 0.59.1: retoma uma comparação interrompida na mesma pasta (progresso.json), se as entradas forem as mesmas
    # (impressão digital dos prints, das referências aprovadas e da reaprovação); senão recomeça do zero, com aviso.
    [switch]$Resume
)

# A referência do jogo decide por SSIM regional. A comparação com o mockup é informativa.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Compare\References.ps1')
$utf8 = [Text.UTF8Encoding]::new($false)
if (-not $PairsFile) { $PairsFile = Join-Path $PSScriptRoot 'Compare\pairs.json' }
if (-not $ApprovedFile) { $ApprovedFile = Join-Path $PSScriptRoot 'Compare\aprovados.json' }
if (-not $CaptureScript) { $CaptureScript = Join-Path $PSScriptRoot 'Capture-NerdWowMockup.ps1' }
if (-not $OutDir) { $OutDir = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-compare\' + (Get-Date).ToString('yyyyMMdd-HHmmss-fff')) }
$ReferenceDir = Get-VisualReferenceRoot $ReferenceDir
$registry = [IO.File]::ReadAllText($ApprovedFile, $utf8) | ConvertFrom-Json
if ($registry.schemaVersion -ne 1) { throw 'Versão do registro de referências inválida.' }

# Reaprovação (0.54.0): uma versão que muda o desenho de propósito lista em reaprovar.json os padrões das cenas
# afetadas. Toda referência dessas cenas aprovada numa versão anterior fica marcada "reaprovar": a nota SSIM segue
# calculada contra ela, mas a referência antiga não é apagada; Approve-NerdWowScene.ps1 registra a nova.
if (-not $ReapprovalFile) { $ReapprovalFile = Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath($ApprovedFile))) 'reaprovar.json' }
$reapproval = $null
if ([IO.File]::Exists($ReapprovalFile)) {
    $reapproval = [IO.File]::ReadAllText($ReapprovalFile, $utf8) | ConvertFrom-Json
    if ($reapproval.schemaVersion -ne 1 -or [string]$reapproval.version -notmatch '^\d+\.\d+\.\d+$') {
        Write-Output "COMPARAÇÃO: Lista de reaprovação inválida: '$ReapprovalFile'."
        exit 2
    }
}
function Get-Reapproval($Reference) {
    if ($null -eq $reapproval -or $null -eq $Reference) { return $null }
    $old = [string]$Reference.version
    if ($old -notmatch '^\d+\.\d+\.\d+$' -or [version]$old -ge [version]$reapproval.version) { return $null }
    foreach ($pattern in @($reapproval.scenes)) {
        if ($Reference.scene -like $pattern) {
            return "Aprovada na $old; a $($reapproval.version) mudou esta cena ($($reapproval.reason)). Reaprove com Approve-NerdWowScene.ps1; a referência antiga fica guardada."
        }
    }
    return $null
}
$stale = @($registry.scenes | Where-Object { $_ -and (Get-Reapproval $_) })
if ($reapproval) {
    Write-Output "REAPROVAR ($($reapproval.version)): $($stale.Count) referência(s) aprovada(s) antes da mudança."
    foreach ($item in $stale) { Write-Output "  REAPROVAR: $($item.scene) · tema $($item.theme) · texto $($item.textSize)% (aprovada na $($item.version))" }
}
if ($ListReapproval) { exit 0 }
if (-not $InputFile) { throw 'Informe -InputFile (ou use -ListReapproval).' }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$data = [IO.File]::ReadAllText($InputFile, $utf8) | ConvertFrom-Json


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


function Get-Prop($Object, [string]$Name) {
    if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { return $Object.$Name }
}
function Get-RectArray($Rect) {
    if ($null -ne $Rect) { return [int[]]@($Rect.left, $Rect.top, $Rect.width, $Rect.height) }
}
# 0.58.0: print e referência são recortados cada um pelo seu retângulo; se os recortes têm tamanhos diferentes
# (janela redimensionada, outra escala, outro leiaute), a cena reprova por tamanho em vez de ser esticada.
# Tolerância de 2 px por lado: o retângulo vem de GetRect × escala efetiva e o arredondamento varia 1 px.
$SizeTolerance = 2
function Get-SizeMismatch($ShotRect, $ReferenceRect) {
    if ($null -eq $ShotRect -or $null -eq $ReferenceRect) { return $null }
    $sw=[int]$ShotRect.width; $sh=[int]$ShotRect.height; $rw=[int]$ReferenceRect.width; $rh=[int]$ReferenceRect.height
    if ([Math]::Abs($sw-$rw) -le $SizeTolerance -and [Math]::Abs($sh-$rh) -le $SizeTolerance) { return $null }
    return "Tamanho diferente: print ${sw}x$sh, referência ${rw}x$rh (tolerância $SizeTolerance px)."
}
# 0.59.2: escala de referência (Processos/Autoteste.md). O autoteste aplica uiScale 0,64 antes das cenas e grava a
# escala em cada print; a referência aprovada grava a sua. Referências sem o campo (aprovadas até a 0.59.1) foram
# feitas em 0,64. Print e referência de escalas diferentes não são comparados: o recorte muda de tamanho e de
# desenho com a escala, e a nota não diria nada sobre a cena.
$ReferenceUiScale = 0.64
$ScaleTolerance = 0.0005
# 0.59.3: e a Escala da interface do NerdWow (80% nas referências aprovadas até a 0.59.2, que não a gravavam). A 0.59.2
# rodou em 100% e as janelas saíram 1,25× maiores: escala diferente também aqui, sem medir.
$ReferenceInterfaceScale = 80
function Get-InterfaceMismatch($Shot, $Reference) {
    $shotScale = Get-Prop $Shot 'interfaceScale'
    $referenceScale = Get-Prop $Reference 'interfaceScale'
    if ($null -eq $referenceScale) { $referenceScale = $ReferenceInterfaceScale; $legacy = ' (referência sem escala registrada: aprovada em 80%)' } else { $legacy = '' }
    if ($null -eq $shotScale) {
        return "Escala diferente: print sem Escala da interface registrada, referência $([int]$referenceScale)%$legacy. Rode o autoteste da 0.59.3 ou mais nova."
    }
    if ([int]$shotScale -eq [int]$referenceScale) { return $null }
    return "Escala diferente: print com Escala da interface $([int]$shotScale)%, referência $([int]$referenceScale)%$legacy. Não comparado."
}
function Get-ScaleMismatch($Shot, $Reference) {
    $interface = Get-InterfaceMismatch $Shot $Reference
    $shotScale = Get-Prop $Shot 'uiScale'
    $referenceScale = Get-Prop $Reference 'uiScale'
    if ($null -eq $referenceScale) { $referenceScale = $ReferenceUiScale; $legacy = ' (referência sem escala registrada: aprovada em 0,64)' } else { $legacy = '' }
    $ref = [double]$referenceScale
    $culture = [Globalization.CultureInfo]::InvariantCulture
    if ($null -eq $shotScale) {
        return "Escala diferente: print sem escala registrada, referência uiScale $($ref.ToString('0.####',$culture))$legacy. Rode o autoteste da 0.59.2 ou mais nova (aplica a escala de referência)."
    }
    $value = [double]$shotScale
    if ([Math]::Abs($value - $ref) -lt $ScaleTolerance) { return $interface }
    return "Escala diferente: print uiScale $($value.ToString('0.####',$culture)), referência uiScale $($ref.ToString('0.####',$culture))$legacy. Não comparado: rode o autoteste fora de combate para ele aplicar a escala de referência."
}
function Get-Scores($Entry, $Metrics) {
    $scores = [ordered]@{}
    if ($Entry.scene -match '^(missoes_|economia_|colecoes_|itens_conta|organizador_|profissoes_)') {
        $names = 'Cabeçalho','Abas','Busca','Chips','Linhas','Detalhes'
        foreach ($i in 0..5) { $scores[$names[$i]] = $Metrics[7+$i]*100 }
    } else { $scores['Janela inteira'] = $Metrics[0]*100 }
    return $scores
}
function Write-Checkpoint([string]$Stage, [string]$Scene, [int]$Index, [string]$Reason) {
    Write-VisualJson (Join-Path $OutDir 'progresso.json') ([ordered]@{
        stage=$Stage; scene=$Scene; index=$Index; total=$shots.Count; updatedAt=(Get-Date).ToString('o')
        reason=$Reason; fingerprint=$fingerprint; pairs=$results.ToArray()
    })
}
# 0.59.1: progresso no console (cena N de M) e na barra do PowerShell.
function Show-Progress([string]$Stage, [int]$Index, [int]$Total) {
    $percent = if ($Total -gt 0) { [int]([Math]::Min(100, 100 * $Index / $Total)) } else { 100 }
    Write-Progress -Activity 'Comparação visual do NerdWow' -Status "$Stage · cena $Index de $Total" -PercentComplete $percent
}
# Impressão digital das entradas: cada print (cena, tema, texto, arquivo, tamanho e data), as referências aprovadas e
# a lista de reaprovação. Igual à da leitura interrompida → as notas já calculadas valem e a comparação continua.
function Get-InputFingerprint($Shots) {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($shot in $Shots) {
        $info = if (Test-Path -LiteralPath $shot.file -PathType Leaf) { Get-Item -LiteralPath $shot.file } else { $null }
        $parts.Add(('{0}|{1}|{2}|{3}|{4}|{5}' -f $shot.scene, $shot.theme, (Get-Prop $shot 'textSize'), $shot.file,
            $(if ($info) { $info.Length } else { -1 }), $(if ($info) { $info.LastWriteTimeUtc.Ticks } else { 0 })))
    }
    foreach ($file in @($ApprovedFile, $ReapprovalFile)) {
        $parts.Add($(if ($file -and [IO.File]::Exists($file)) { [IO.File]::ReadAllText($file, $utf8) } else { '' }))
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($parts -join "`n"))).Replace('-', '') }
    finally { $sha.Dispose() }
}
function Measure-Shot($Shot, [string]$Reference, $Rect, [string]$Prefix) {
    if (-not (Test-Path -LiteralPath $Reference -PathType Leaf)) { throw "Imagem ausente: '$Reference'." }
    return [NerdWowImageCompare]::Compare($Shot.file, (Get-RectArray (Get-Prop $Shot 'rect')), $Reference, (Get-RectArray $Rect), $Prefix)
}

$shots = @($data.shots | Where-Object { $_ })
$results = New-Object System.Collections.Generic.List[object]
$fingerprint = Get-InputFingerprint $shots
$previous = @()
$checkpointFile = Join-Path $OutDir 'progresso.json'
if ($Resume -and [IO.File]::Exists($checkpointFile)) {
    $old = [IO.File]::ReadAllText($checkpointFile, $utf8) | ConvertFrom-Json
    $oldPairs = @(Get-Prop $old 'pairs' | Where-Object { $_ })
    if ((Get-Prop $old 'fingerprint') -eq $fingerprint -and $oldPairs.Count -gt 0) {
        $previous = $oldPairs
        Write-Output "  RETOMADA: $($previous.Count) de $($shots.Count) cenas já comparadas na leitura interrompida; continua de onde parou."
    } elseif ($oldPairs.Count -gt 0) {
        Write-Output '  RECOMEÇO: os prints, as referências aprovadas ou a reaprovação mudaram desde a leitura interrompida; a comparação recomeça do zero.'
    }
}
$byKey = @{}
foreach ($reference in @($registry.scenes | Where-Object { $_ })) {
    $key = "$($reference.scene)/$($reference.theme)/$($reference.textSize)"
    if ($byKey.ContainsKey($key)) { throw "Referência duplicada: $key." }
    $byKey.Add($key, $reference)
}
$mockupDir = Join-Path $OutDir 'mockup'
$width = if ($data.screenWidth -gt 0) { $data.screenWidth } else { 1920 }
$height = if ($data.screenHeight -gt 0) { $data.screenHeight } else { 1080 }
$stage = 'referência do jogo'; $scene = ''; $i = 0
try {
    foreach ($shot in $shots) {
        $i++; $scene=$shot.scene; $theme=$shot.theme; $size=Get-Prop $shot 'textSize'
        Show-Progress $stage $i $shots.Count
        if ($i -le $previous.Count -and $previous[$i-1].scene -eq $scene -and $previous[$i-1].theme -eq $theme) {
            # Nota já calculada na leitura interrompida (mesma impressão digital): vale como está.
            $results.Add($previous[$i-1])
            continue
        }
        Write-Checkpoint $stage $scene $i ''
        $printName = Split-Path -Leaf $shot.file
        $entry = [pscustomobject][ordered]@{
            label="$scene · tema $theme · texto $size%"; scene=$scene; theme=$theme; textSize=$size
            print=$printName; stamp=$(if ($printName -match '^WoWScrnShot_(\d{6}_\d{6})') { $Matches[1] })
            requestedStamp=Get-Prop $shot 'stamp'; status='aguardando aprovação'; reason=''; referenceVersion=$null
            ssim=$null; deltaE=$null; regionScores=$null; regions=''; prefix=$null; mockup=$null
        }
        $reference = $byKey["$scene/$theme/$size"]
        if (-not (Test-Path -LiteralPath $shot.file -PathType Leaf)) {
            $entry.status='erro'; $entry.reason='Print do jogo não encontrado.'
        } elseif ($reference) {
            try {
                $entry.referenceVersion=$reference.version
                $scaleWhy=Get-ScaleMismatch $shot $reference
                $sizeWhy=if ($scaleWhy) { $null } else { Get-SizeMismatch (Get-Prop $shot 'rect') (Get-Prop $reference 'rect') }
                if ($scaleWhy) {
                    # 0.59.2: escalas diferentes não são comparadas nem levadas a reaprovação.
                    $entry.status='escala diferente'; $entry.reason=$scaleWhy
                } elseif ($sizeWhy) {
                    # 0.58.0: janela de outro tamanho não é comparada; redimensionar mascarava a diferença.
                    $entry.status='reprovado'; $entry.reason=$sizeWhy
                } else {
                    $name='par{0:D2}' -f $i
                    $m=Measure-Shot $shot (Get-VisualReferencePath $ReferenceDir $reference.file) (Get-Prop $reference 'rect') (Join-Path $OutDir $name)
                    $entry.prefix=$name; $entry.ssim=$m[0]; $entry.deltaE=$m[1]
                    $entry.regionScores=Get-Scores $entry $m
                    $entry.regions=(@(foreach ($region in $entry.regionScores.Keys) { '{0} {1:N1}' -f $region,$entry.regionScores[$region] }) -join ' · ')
                    $failed=@($entry.regionScores.Keys | Where-Object { $entry.regionScores[$_] -lt 85 })
                    $entry.status=if ($failed.Count) { 'reprovado' } else { 'aprovado' }
                    if ($failed.Count) { $entry.reason='Abaixo de 85: ' + ($failed -join ', ') }
                }
                $again=if ($scaleWhy) { $null } else { Get-Reapproval $reference }
                if ($again) {
                    # A nota contra a referência antiga é informativa: a cena mudou de propósito e espera nova aprovação.
                    $entry.status='reaprovar'; $entry.reason=(@($entry.reason,$again) | Where-Object { $_ }) -join ' '
                }
            } catch { $entry.status='erro'; $entry.reason=$_.Exception.Message }
        }
        $results.Add($entry)
        Write-Output "  PAR $i de $($shots.Count): $($entry.label) → $($entry.status) · $($entry.regions) $($entry.reason)"
    }
    if ($previous.Count -gt 0) {
        $reused = [Math]::Min($previous.Count, $shots.Count)
        Write-Output "  Notas retomadas: $reused; calculadas agora: $($shots.Count - $reused)."
        foreach ($entry in ($results | Select-Object -First $reused)) {
            Write-Output "  PAR (retomado): $($entry.label) → $($entry.status) · $($entry.regions) $($entry.reason)"
        }
    }
    Write-VisualJson (Join-Path $OutDir 'notas.json') $results.ToArray()
    $stage='distância do mockup'; $i=0
    $captures=@{}
    $pairError=$null
    try { $pairs=[IO.File]::ReadAllText($PairsFile, $utf8) | ConvertFrom-Json }
    catch { $pairError="Configuração do mockup: $($_.Exception.Message)" }
    foreach ($shot in $shots) {
        $entry=$results[$i]; $i++; $scene=$shot.scene; $theme=$shot.theme
        Show-Progress $stage $i $shots.Count
        if ($i % 10 -eq 0 -or $i -eq $shots.Count) { Write-Output "  Distância do mockup: cena $i de $($shots.Count)" }
        if ($null -ne (Get-Prop $entry 'mockup')) { continue }
        Write-Checkpoint $stage $scene $i ''
        try {
            $file=[string](Get-Prop $shot 'mockupFile'); $rect=Get-Prop $shot 'mockupRect'
            if (-not $file) {
                if ($pairError) { throw $pairError }
                if (-not $pairs.pairs.PSObject.Properties[$scene]) {
                    $why=Get-Prop $pairs.withoutPair $scene
                    if (-not $why) { $why='Cena sem par no mockup.' }
                    throw $why
                }
                if ((Get-Prop $pairs 'themes') -and $pairs.themes -notcontains $theme) { throw 'Tema sem par no mockup.' }
                if ($scene -notmatch '^[a-z0-9_]+$' -or $theme -notmatch '^[a-z0-9_]+$') { throw 'Cena ou tema inválido.' }
                $name="mockup-$scene-$theme-${width}x$height"
                $file=Join-Path $mockupDir "$name.png"
                $meta=Join-Path $mockupDir "$name.json"
                if (-not (Test-Path -LiteralPath $meta -PathType Leaf) -or -not (Test-Path -LiteralPath $file -PathType Leaf)) {
                    if ($NoCapture) { throw 'Captura do mockup desativada.' }
                    if (-not $captures.ContainsKey($name)) {
                        Write-Output "  MOCKUP: capturando $scene/$theme ($i/$($shots.Count))"
                        $log = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $CaptureScript -Scene $scene -Theme $theme -Width $width -Height $height -OutDir $mockupDir -PairsFile $PairsFile 2>&1)
                        $captures[$name] = if ($LASTEXITCODE -ne 0) { "Captura do mockup (código $LASTEXITCODE): " + ($log -join ' ') } else { '' }
                    }
                    if ($captures[$name]) { throw $captures[$name] }
                }
                $rect=Get-Prop ([IO.File]::ReadAllText($meta, $utf8) | ConvertFrom-Json) 'rect'
            }
            $name='mockup{0:D2}' -f $i
            $m=Measure-Shot $shot $file $rect (Join-Path $OutDir $name)
            $entry.mockup=[pscustomobject]@{ ssim=$m[0]; deltaE=$m[1]; regionScores=(Get-Scores $entry $m); prefix=$name }
        } catch {
            $entry.mockup=[pscustomobject]@{ reason=$_.Exception.Message }
            Write-Output "  MOCKUP: $scene/$theme → $($entry.mockup.reason)"
        }
    }
    $stage='relatório HTML'
    Write-Checkpoint $stage '' $i ''
    $htmlRows=foreach ($entry in $results) {
        $title=[Net.WebUtility]::HtmlEncode("$($entry.label) — $($entry.status)")
        $detail=[Net.WebUtility]::HtmlEncode("$($entry.regions) $($entry.reason)")
        $mockupPrefix=Get-Prop $entry.mockup 'prefix'
        $diagnostic=if ($mockupPrefix) { "SSIM $($entry.mockup.ssim) · ΔE $($entry.mockup.deltaE)" } else { [Net.WebUtility]::HtmlEncode($entry.mockup.reason) }
        $images=foreach ($pair in @(@($entry.prefix,'Referência do jogo'),@($mockupPrefix,'Mockup'))) {
            if ($pair[0]) {
                "<p>$($pair[1])</p><img alt='Jogo' src='$($pair[0])-jogo.png'> <img alt='$($pair[1])' src='$($pair[0])-mockup.png'> <img alt='Diferença' src='$($pair[0])-diferenca.png'>"
            }
        }
        "<section><h2>$title</h2><p>$detail</p><p>Distância do mockup: $diagnostic</p>$images</section>"
    }
    $report=Join-Path $OutDir 'relatorio.html'
    [IO.File]::WriteAllText($report, ('<!doctype html><html lang="pt-BR"><meta charset="utf-8"><title>NerdWow · comparação visual</title><style>img{width:31%;max-width:600px}</style><h1>Referências do jogo · SSIM ≥ 85 por região</h1>' + ($htmlRows -join "`n") + '</html>'), $utf8)
    Write-VisualJson (Join-Path $OutDir 'notas.json') $results.ToArray()
    Write-Checkpoint 'concluída' '' $i ''
    Write-Progress -Activity 'Comparação visual do NerdWow' -Completed
    Write-Output "  Relatório: $report"
    $again=@($results | Where-Object status -eq 'reaprovar')
    if ($again.Count) { Write-Output "  Reaprovar: $($again.Count) par(es) com referência anterior à $($reapproval.version) (veja REAPROVAR acima)." }
    if (@($results | Where-Object status -eq 'erro').Count) { exit 2 }
    $scaled=@($results | Where-Object status -eq 'escala diferente')
    if ($scaled.Count) { Write-Output "  Escala diferente: $($scaled.Count) par(es) não comparados (print e referência em escalas diferentes)." }
    if (@($results | Where-Object { $_.status -eq 'reprovado' -or $_.status -eq 'escala diferente' }).Count) { exit 1 }
    exit 0
} catch {
    Write-Checkpoint $stage $scene $i $_.Exception.Message
    Write-Output "COMPARAÇÃO: $stage · $scene ($i/$($shots.Count)) — $($_.Exception.Message)"
    exit 2
}
