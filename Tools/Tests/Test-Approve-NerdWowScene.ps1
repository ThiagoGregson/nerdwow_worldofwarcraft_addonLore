[CmdletBinding()]
param()

# Modo -Pendentes do Approve-NerdWowScene.ps1 (0.59.0): leitura do relatório em UTF-8, estados pendentes, -Pular e total.
# A execução real (prints e aprovados.json) fica de fora: aqui a pasta do jogo é simulada e o leitor só roda quando há
# pendentes, caso em que falha de propósito (sem SavedVariables) depois de mostrar o total.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$tool = Join-Path (Split-Path -Parent $PSScriptRoot) 'Approve-NerdWowScene.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-approve-tests-' + [guid]::NewGuid().ToString('N'))
$passed = 0

function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Write-Report([string]$Path, [object[]]$Pairs) {
    $json = [ordered]@{ version = '0.59.0'; pairs = $Pairs } | ConvertTo-Json -Depth 5
    [IO.File]::WriteAllText($Path, $json, [Text.UTF8Encoding]::new($true))
}
function Pair([string]$Scene, [string]$Status) { return [ordered]@{ scene = $Scene; theme = 'nerdistorias'; textSize = 100; status = $Status } }
function Invoke-Tool([string[]]$Arguments) {
    # O erro do filho chega pelo stderr: com Stop, o 2>&1 do Windows PowerShell 5.1 o lançaria aqui.
    $ErrorActionPreference = 'Continue'
    $output = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tool @Arguments 2>&1) -join "`n"
    return [pscustomobject]@{ Code = $LASTEXITCODE; Text = $output }
}

try {
    $retail = Join-Path $root '_retail_'
    New-Item -ItemType Directory -Path $retail -Force | Out-Null
    $report = Join-Path $root 'relatorio.json'

    # A saída do processo filho passa pela página de código do console: o travessão pode virar hífen.
    # 1. Só pendentes de pergaminho: puladas por padrão, nada a aprovar e o leitor não roda.
    Write-Report $report @((Pair 'vendedor' 'aguardando aprovação'), (Pair 'missoes_registro' 'aprovado'))
    $r = Invoke-Tool @('-Pendentes', '-Relatorio', $report, '-RetailPath', $retail)
    Assert ($r.Code -eq 0) "Saída inesperada: $($r.Text)"
    Assert ($r.Text -match 'Cenas pendentes a aprovar: 0 \(puladas: 1 . vendedor\)') "Total sem as puladas: $($r.Text)"
    Assert ($r.Text -match 'Total aprovado: 0 de 0') "Total final ausente: $($r.Text)"
    $passed++

    # 2. O acento de "aguardando aprovação" e "reaprovar" contam; reprovado e erro, não; -Pular @() não pula nada.
    Write-Report $report @((Pair 'missoes_historias' 'aguardando aprovação'), (Pair 'organizador' 'reaprovar'),
        (Pair 'vendedor' 'aguardando aprovação'), (Pair 'bolsa' 'reprovado'), (Pair 'banco' 'erro'))
    $r = Invoke-Tool @('-Pendentes', '-Relatorio', $report, '-RetailPath', $retail, '-Pular', 'vendedor')
    Assert ($r.Text -match 'Cenas pendentes a aprovar: 2 \(puladas: 1') "Pendentes mal contadas: $($r.Text)"
    Assert ($r.Code -ne 0) 'Sem SavedVariables, o leitor deveria falhar e o erro aparecer.'
    $passed++

    Write-Report $report @((Pair 'vendedor' 'reaprovar'),(Pair 'notificacoes' 'reaprovar'),(Pair 'notificacoes_historico' 'reaprovar'))
    $r = Invoke-Tool @('-Pendentes','-Relatorio',$report,'-RetailPath',$retail,'-Pular','vendedor, notificacoes,notificacoes_historico')
    Assert ($r.Code -eq 0 -and $r.Text -match 'Puladas \(3\): vendedor/.+notificacoes/.+notificacoes_historico/' -and $r.Text -match 'Aprovadas \(0\)') $r.Text
    $passed++
    $text = (& $tool -Pendentes -Relatorio $report -RetailPath $retail -Pular @('vendedor','notificacoes','notificacoes_historico')) -join "`n"
    Assert ($text -match 'Puladas \(3\): vendedor/.+notificacoes/.+notificacoes_historico/' -and $text -match 'Aprovadas \(0\)') $text
    $passed++

    # 3. Relatório ausente: erro com a instrução.
    $r = Invoke-Tool @('-Pendentes', '-Relatorio', (Join-Path $root 'nao-existe.json'), '-RetailPath', $retail)
    Assert ($r.Code -ne 0 -and $r.Text -match 'Relatório não encontrado') "Erro do relatório ausente: $($r.Text)"
    $passed++

    # 4. -Cena e -Pendentes juntos não combinam (conjuntos de parâmetros).
    $r = Invoke-Tool @('-Pendentes', '-Cena', 'bolsa', '-Relatorio', $report, '-RetailPath', $retail)
    Assert ($r.Code -ne 0) "-Cena com -Pendentes deveria ser recusado: $($r.Text)"
    $passed++
} finally {
    if ([IO.Directory]::Exists($root)) { [IO.Directory]::Delete($root, $true) }
}
Write-Output "Approve-NerdWowScene -Pendentes: $passed casos aprovados."
