[CmdletBinding()]
param()

# Descoberta da pasta _retail_ (Tools\GamePath.ps1, 0.56.2): ordem parâmetro → Tools\local.json → registro do Windows →
# erro com instruções. O registro é simulado numa chave temporária em HKCU (apagada no fim); o local.json, em %TEMP%.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'GamePath.ps1')
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('NerdWow-gamepath-tests-' + [guid]::NewGuid().ToString('N'))
$registryKey = 'HKCU:\Software\NerdWowGamePathTest-' + [guid]::NewGuid().ToString('N')
$passed = 0

function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function Expect-Failure([scriptblock]$Action, [string]$Pattern) {
    $message = $null
    try { & $Action | Out-Null } catch { $message = $_.Exception.Message }
    Assert ($null -ne $message -and $message -match $Pattern) "Falha esperada não observada ($Pattern): $message"
    $script:passed++
}
function Write-Config([string]$Path, [string]$Text) { [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false)) }
function Json-Path([string]$Path) { return $Path.Replace('\', '\\') }

try {
    $game = Join-Path $fixtureRoot 'World of Warcraft'
    $retail = Join-Path $game '_retail_'
    New-Item -ItemType Directory -Path $retail -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $retail 'Wow.exe'), 'jogo simulado')
    $stale = Join-Path $fixtureRoot 'Antigo\World of Warcraft'
    New-Item -ItemType Directory -Path (Join-Path $stale '_retail_') -Force | Out-Null
    $config = Join-Path $fixtureRoot 'local.json'
    $absent = Join-Path $fixtureRoot 'sem-config.json'
    $noKeys = @("$registryKey-inexistente")

    # 1. O parâmetro vence tudo, mesmo com local.json e registro.
    Write-Config $config ('{ "retailPath": "' + (Json-Path $stale) + '" }')
    $result = Resolve-NerdWowRetailPath -RetailPath $retail -LocalConfigFile $config -RegistryKeys $noKeys
    Assert ($result.Path -eq $retail -and $result.Source -match 'parâmetro') "Parâmetro ignorado: $($result.Path) · $($result.Source)"
    $passed++

    # 2. Sem parâmetro, vale o local.json.
    Write-Config $config ('{ "retailPath": "' + (Json-Path $retail) + '" }')
    $result = Resolve-NerdWowRetailPath -LocalConfigFile $config -RegistryKeys $noKeys
    Assert ($result.Path -eq $retail -and $result.Source -eq 'Tools\local.json') "local.json ignorado: $($result.Path) · $($result.Source)"
    $passed++

    # 3. local.json presente e inválido é erro, não cai para o registro em silêncio.
    Write-Config $config '{ "retailPath": '
    Expect-Failure { Resolve-NerdWowRetailPath -LocalConfigFile $config -RegistryKeys $noKeys } 'local\.json ilegível'
    Write-Config $config '{ "outro": "x" }'
    Expect-Failure { Resolve-NerdWowRetailPath -LocalConfigFile $config -RegistryKeys $noKeys } 'sem o campo retailPath'
    Write-Config $config ('{ "retailPath": "' + (Json-Path (Join-Path $fixtureRoot 'nao-existe')) + '" }')
    Expect-Failure { Resolve-NerdWowRetailPath -LocalConfigFile $config -RegistryKeys $noKeys } 'não existe'

    # 4. Sem local.json, a chave InstallPath do registro (pasta _retail_ ou pasta do jogo) com o Wow.exe.
    New-Item -Path $registryKey -Force | Out-Null
    New-ItemProperty -Path $registryKey -Name InstallPath -Value ($retail + '\') -Force | Out-Null
    $result = Resolve-NerdWowRetailPath -LocalConfigFile $absent -RegistryKeys @($registryKey)
    Assert ($result.Path -eq $retail -and $result.Source -match 'registro') "Registro ignorado: $($result.Path) · $($result.Source)"
    $passed++
    Set-ItemProperty -Path $registryKey -Name InstallPath -Value $game
    $result = Resolve-NerdWowRetailPath -LocalConfigFile $absent -RegistryKeys @($registryKey)
    Assert ($result.Path -eq $retail) "Pasta do jogo no registro sem _retail_: $($result.Path)"
    $passed++

    # 5. Registro apontando para uma instalação movida (sem Wow.exe): erro que mostra a pasta antiga e como informar.
    Set-ItemProperty -Path $registryKey -Name InstallPath -Value $stale
    Expect-Failure { Resolve-NerdWowRetailPath -LocalConfigFile $absent -RegistryKeys @($registryKey) } 'sem Wow\.exe.*-RetailPath.*retailPath'

    # 6. Nada encontrado: erro com as duas formas de informar.
    Expect-Failure { Resolve-NerdWowRetailPath -LocalConfigFile $absent -RegistryKeys $noKeys } 'não encontrada.*Nenhuma instalação.*-RetailPath'

    # 7. As ferramentas mostram o caminho usado (implantação em -WhatIf num jogo simulado).
    $addOns = Join-Path $retail 'Interface\AddOns'
    New-Item -ItemType Directory -Path $addOns -Force | Out-Null
    $deploy = Join-Path (Split-Path -Parent $PSScriptRoot) 'Deploy-NerdWow.ps1'
    $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& '$deploy' -RetailPath '$retail' -WhatIf" 2>&1 | Out-String
    Assert ($output -match [regex]::Escape("Pasta do jogo: $retail (origem: parâmetro -RetailPath)")) "Implantação sem o caminho usado:`n$output"
    $passed++

    Write-Output "Test-GamePath: $passed cenários aprovados."
} finally {
    if (Test-Path -LiteralPath $registryKey) { Remove-Item -LiteralPath $registryKey -Recurse -Force }
    if (Test-Path -LiteralPath $fixtureRoot) { Remove-Item -LiteralPath $fixtureRoot -Recurse -Force }
}
