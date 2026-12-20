# Pasta _retail_ do World of Warcraft (0.56.2), comum a Deploy-NerdWow.ps1, Read-NerdWowSelfTest.ps1 e
# Approve-NerdWowScene.ps1. Nenhum caminho fixo: a pasta vem, nesta ordem,
#   1. do parâmetro -RetailPath da ferramenta;
#   2. de Tools\local.json, arquivo desta máquina fora do repositório (.gitignore): { "retailPath": "X:\\...\\_retail_" };
#   3. da chave de instalação do World of Warcraft no registro do Windows (InstallPath, gravada pelo Battle.net);
#   4. senão, erro dizendo como informar o caminho.
# Um local.json presente e inválido (JSON quebrado, sem retailPath ou pasta inexistente) é erro, nunca pulado em silêncio.
# A chave do registro só vale quando a pasta indicada tem o Wow.exe (uma instalação movida deixa a chave antiga).

$script:NerdWowRetailRegistryKeys = @(
    'HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft',
    'HKLM:\SOFTWARE\Blizzard Entertainment\World of Warcraft'
)

function Get-NerdWowLocalConfigPath {
    return Join-Path $PSScriptRoot 'local.json'
}

# Devolve [pscustomobject]@{ Path; Source } ou lança o erro com as instruções.
function Resolve-NerdWowRetailPath {
    param(
        [string]$RetailPath,
        [string]$LocalConfigFile,
        [string[]]$RegistryKeys
    )
    if (-not [string]::IsNullOrWhiteSpace($RetailPath)) {
        return [pscustomobject]@{ Path = [IO.Path]::GetFullPath($RetailPath).TrimEnd('\', '/'); Source = 'parâmetro -RetailPath' }
    }
    if ([string]::IsNullOrWhiteSpace($LocalConfigFile)) { $LocalConfigFile = Get-NerdWowLocalConfigPath }
    if (-not $PSBoundParameters.ContainsKey('RegistryKeys')) { $RegistryKeys = $script:NerdWowRetailRegistryKeys }
    $help = "Informe a pasta com -RetailPath 'X:\...\World of Warcraft\_retail_' ou crie '$LocalConfigFile' com " +
        '{ "retailPath": "X:\\...\\World of Warcraft\\_retail_" }.'

    if ([IO.File]::Exists($LocalConfigFile)) {
        try { $config = [IO.File]::ReadAllText($LocalConfigFile, [Text.Encoding]::UTF8) | ConvertFrom-Json }
        catch { throw "Tools\local.json ilegível ('$LocalConfigFile'): $($_.Exception.Message). $help" }
        $value = if ($config -and $config.PSObject.Properties['retailPath']) { [string]$config.retailPath } else { '' }
        if ([string]::IsNullOrWhiteSpace($value)) { throw "Tools\local.json sem o campo retailPath ('$LocalConfigFile'). $help" }
        $path = [IO.Path]::GetFullPath($value).TrimEnd('\', '/')
        if (-not [IO.Directory]::Exists($path)) { throw "A pasta do Tools\local.json não existe: '$path'. $help" }
        return [pscustomobject]@{ Path = $path; Source = 'Tools\local.json' }
    }

    $stale = @()
    foreach ($key in @($RegistryKeys)) {
        $install = $null
        try { $install = (Get-ItemProperty -LiteralPath $key -Name InstallPath -ErrorAction Stop).InstallPath } catch { continue }
        if ([string]::IsNullOrWhiteSpace($install)) { continue }
        $root = [IO.Path]::GetFullPath($install).TrimEnd('\', '/')
        # O Battle.net grava a pasta _retail_; algumas instalações gravam a pasta do jogo.
        $candidates = @($root)
        if ((Split-Path -Leaf $root) -ine '_retail_') { $candidates += (Join-Path $root '_retail_') }
        foreach ($candidate in $candidates) {
            if ([IO.File]::Exists((Join-Path $candidate 'Wow.exe'))) {
                return [pscustomobject]@{ Path = $candidate; Source = "registro do Windows ($key)" }
            }
        }
        $stale += "$key → '$root' (sem Wow.exe)"
    }
    $found = if ($stale.Count) { ' O registro aponta para uma pasta sem o jogo: ' + ($stale -join '; ') + '.' } else { ' Nenhuma instalação no registro do Windows.' }
    throw "Pasta do World of Warcraft (_retail_) não encontrada.$found $help"
}
