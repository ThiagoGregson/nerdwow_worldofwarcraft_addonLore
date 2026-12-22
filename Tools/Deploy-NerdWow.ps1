[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$SourcePath,
    # 0.56.2: sem caminho fixo. Sem -AddOnsPath, o destino é <_retail_>\Interface\AddOns, com a pasta do jogo de
    # -RetailPath, de Tools\local.json ou do registro do Windows (GamePath.ps1).
    [string]$AddOnsPath,
    [string]$RetailPath,
    # 0.54.0: versão da entrega (MAJOR.MINOR.PATCH). Informada, o "## Version:" do TOC precisa ser igual a ela, ou nada
    # é implantado (Versionamento.md: a versão do TOC acompanha a entrega).
    [string]$Version
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'GamePath.ps1')

function Get-AbsolutePath([string]$Path) {
    return [IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
}

function Get-ContentHash([string]$Path) {
    # InputStream evita a resolução do provider que falha sob -WhatIf no PowerShell 5.1.
    $stream = [IO.File]::OpenRead($Path)
    try { return (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
    finally { $stream.Dispose() }
}

function Assert-NoLink([string]$Path) {
    # Verifica cada ancestral existente, inclusive links pendentes.
    $current = $Path
    while ($current) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Implantação recusada: junção ou link simbólico em '$current'."
        }
        $current = Split-Path -Parent $current
    }
}

function Assert-WithinDestination([string]$Path) {
    $absolute = Get-AbsolutePath $Path
    if (-not $absolute.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "Operação fora da pasta NerdWow recusada: '$absolute'."
    }
    Assert-NoLink $absolute
}

function Get-SafeTree([string]$Root) {
    foreach ($item in Get-ChildItem -LiteralPath $Root -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Implantação recusada: junção ou link simbólico em '$($item.FullName)'."
        }
        $item
        if ($item.PSIsContainer) { Get-SafeTree $item.FullName }
    }
}

function Assert-ReleaseVersion([string]$TocVersion, [string]$Source) {
    $repository = Split-Path -Parent $Source
    if (-not (Test-Path -LiteralPath (Join-Path $repository '.git'))) { return }
    # Confia somente no checkout informado, inclusive quando a automação roda com outra conta do Windows.
    $gitPath = $repository.Replace('\', '/')
    $subjects = & git -c "safe.directory=$gitPath" -C $repository log --first-parent --format=%s
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao consultar o histórico de versões do checkout.' }
    foreach ($subject in $subjects) {
        if ($subject -match '^(?:Versão:\s*|v)?(\d+\.\d+\.\d+)(?=\s|$)') {
            $released = $Matches[1]
            if ([version]$TocVersion -lt [version]$released) {
                throw "TOC desatualizado: '$TocVersion' está atrás da versão '$released' registrada no histórico do git."
            }
            return
        }
    }
}

try {
    if ([string]::IsNullOrWhiteSpace($SourcePath)) {
        $SourcePath = Join-Path (Split-Path -Parent $PSScriptRoot) 'NerdWow'
    }
    $source = Get-AbsolutePath $SourcePath
    if ([string]::IsNullOrWhiteSpace($AddOnsPath)) {
        $game = Resolve-NerdWowRetailPath -RetailPath $RetailPath
        $AddOnsPath = Join-Path $game.Path 'Interface\AddOns'
        Write-Host "Pasta do jogo: $($game.Path) (origem: $($game.Source))"
    } else { Write-Host "Destino informado: $AddOnsPath (parâmetro -AddOnsPath)" }
    $addOns = Get-AbsolutePath $AddOnsPath
    $destination = Get-AbsolutePath (Join-Path $addOns 'NerdWow')
    if ((Split-Path -Leaf $source) -ine 'NerdWow') {
        throw 'A pasta de origem deve se chamar NerdWow.'
    }
    if ((Split-Path -Leaf $addOns) -ine 'AddOns' -or
        (Split-Path -Leaf (Split-Path -Parent $addOns)) -ine 'Interface') {
        throw 'Informe a pasta Interface\AddOns como destino base.'
    }
    if (-not (Test-Path -LiteralPath $source -PathType Container)) {
        throw "Origem não encontrada: '$source'."
    }
    if (-not (Test-Path -LiteralPath $addOns -PathType Container)) {
        throw "Pasta Interface\AddOns não encontrada: '$addOns'."
    }
    Assert-NoLink $source
    Assert-NoLink $destination
    if ($source -ieq $destination -or
        $source.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase) -or
        $destination.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Origem e destino não podem coincidir nem estar contidos um no outro.'
    }
    $destinationItem = Get-Item -LiteralPath $destination -Force -ErrorAction SilentlyContinue
    if ($destinationItem -and -not $destinationItem.PSIsContainer) {
        throw "O destino NerdWow não é uma pasta: '$destination'."
    }

    # Lua no carregamento; fontes, licenças e texturas explicitamente declaradas no metadado.
    $tocPath = Join-Path $source 'NerdWow.toc'
    if (-not (Test-Path -LiteralPath $tocPath -PathType Leaf)) {
        throw "TOC não encontrado: '$tocPath'."
    }
    Assert-NoLink $tocPath
    $tocLines = [IO.File]::ReadAllLines($tocPath, [Text.Encoding]::UTF8)
    $tocVersions = @($tocLines | ForEach-Object { if ($_ -match '^##\s*Version:\s*(.*?)\s*$') { $Matches[1] } })
    if ($tocVersions.Count -ne 1) { throw "O TOC precisa de exatamente um '## Version:' (encontrados: $($tocVersions.Count))." }
    if ($tocVersions[0] -notmatch '^\d+\.\d+\.\d+$') { throw "Versão inválida no TOC: '$($tocVersions[0])'." }
    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Versão informada inválida: '$Version' (use MAJOR.MINOR.PATCH)." }
        if ($tocVersions[0] -ne $Version) {
            throw "Versão divergente: o TOC diz '$($tocVersions[0])' e a entrega é '$Version'. Atualize o '## Version:' do NerdWow.toc."
        }
    }
    Assert-ReleaseVersion $tocVersions[0] $source
    $manifest = @{ 'NerdWow.toc' = $tocPath }
    # Bindings.xml (0.25.0): o cliente o lê da raiz do addon sem que o TOC o liste; vai junto quando existe.
    $bindingsPath = Join-Path $source 'Bindings.xml'
    if (Test-Path -LiteralPath $bindingsPath -PathType Leaf) { Assert-NoLink $bindingsPath; $manifest['Bindings.xml'] = $bindingsPath }
    $entries = @()
    $assetsDeclared = $false
    foreach ($line in $tocLines) {
        if ($line -match '^##\s*X-NerdWow-Assets:\s*(.*)$') {
            if ($assetsDeclared) { throw 'Metadado X-NerdWow-Assets duplicado.' }
            $assetsDeclared = $true
            foreach ($asset in $Matches[1].Split(',')) {
                $entries += @{ Relative = $asset.Trim().Replace('/', '\'); Asset = $true }
            }
            continue
        }
        $relative = $line.Trim().Replace('/', '\')
        if (-not $relative -or $relative.StartsWith('#')) { continue }
        $entries += @{ Relative = $relative; Asset = $false }
    }
    $luaCount = 0
    foreach ($entry in $entries) {
        $relative = $entry.Relative
        $validExtension = if ($entry.Asset) {
            # Fontes e licenças em Fonts; texturas do livro (TGA) e a origem delas em Art.
            $relative -match '^Fonts\\[A-Za-z0-9][A-Za-z0-9._-]*\.(ttf|txt)$' -or
            $relative -match '^Art\\[A-Za-z0-9][A-Za-z0-9._-]*\.(tga|txt)$'
        } else { [IO.Path]::GetExtension($relative) -ieq '.lua' }
        if ([IO.Path]::IsPathRooted($relative) -or $relative.Contains(':') -or
            $relative -match '(^|\\)\.{1,2}(\\|$)' -or
            $relative -match '(^|\\)(Tests|\.git)(\\|$)' -or
            -not $validExtension) {
            throw "Entrada de execução inválida no TOC: '$relative'."
        }
        $filePath = Get-AbsolutePath (Join-Path $source $relative)
        if (-not $filePath.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase)) {
            throw "Entrada do TOC fora da origem: '$relative'."
        }
        Assert-NoLink $filePath
        if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
            throw "Arquivo de execução não encontrado: '$filePath'."
        }
        if ($manifest.ContainsKey($relative)) { throw "Entrada duplicada no TOC: '$relative'." }
        $manifest[$relative] = $filePath
        if (-not $entry.Asset) { $luaCount++ }
    }
    if ($luaCount -lt 1) { throw 'O TOC não lista arquivos de execução.' }

    $existing = @()
    if ($destinationItem) { $existing = @(Get-SafeTree $destination) }
    $directories = @{}
    foreach ($relative in $manifest.Keys) {
        $parent = Split-Path -Parent $relative
        while ($parent) {
            $directories[$parent] = $true
            $parent = Split-Path -Parent $parent
        }
    }
    $created = @(); $updated = @(); $unchanged = @(); $removed = @(); $createdDirectories = @()
    foreach ($relative in @($manifest.Keys | Sort-Object)) {
        $target = Join-Path $destination $relative
        Assert-WithinDestination $target
        $item = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
        if (-not $item -or $item.PSIsContainer) { $created += $relative }
        elseif ((Get-ContentHash $manifest[$relative]) -ne
                (Get-ContentHash $target)) { $updated += $relative }
        else { $unchanged += $relative }
    }
    # Arquivos que precisam virar diretórios também são excedentes.
    $obsolete = @($existing | Where-Object {
        $relative = $_.FullName.Substring($destination.Length + 1)
        if ($_.PSIsContainer) { -not $directories.ContainsKey($relative) }
        else { -not $manifest.ContainsKey($relative) }
    } | Sort-Object { $_.FullName.Length } -Descending)

    if (-not $PSCmdlet.ShouldProcess($destination, 'Espelhar somente os arquivos de execução de NerdWow')) { return }

    # Nenhuma gravação ocorre antes da validação de todos os caminhos e entradas.
    foreach ($item in $obsolete) {
        Assert-WithinDestination $item.FullName
        if ($item.PSIsContainer -and @(Get-ChildItem -LiteralPath $item.FullName -Force).Count) {
            throw "Pasta excedente não está vazia; implantação interrompida: '$($item.FullName)'."
        }
        Remove-Item -LiteralPath $item.FullName -Force
        $relative = $item.FullName.Substring($destination.Length + 1)
        $removed += $relative
        Write-Host "Removido: $relative"
    }
    foreach ($relative in @('') + @($directories.Keys | Sort-Object Length)) {
        $path = $destination
        if ($relative) { $path = Join-Path $destination $relative; Assert-WithinDestination $path }
        else { Assert-NoLink $destination }
        if (-not (Test-Path -LiteralPath $path -PathType Container)) {
            New-Item -ItemType Directory -Path $path | Out-Null
            $createdDirectories += $path
            Write-Host "Pasta criada: $path"
        }
    }
    foreach ($relative in $created + $updated) {
        $target = Join-Path $destination $relative
        Assert-WithinDestination $target
        Assert-NoLink $manifest[$relative]
        Copy-Item -LiteralPath $manifest[$relative] -Destination $target -Force
        if ((Get-ContentHash $target) -ne (Get-ContentHash $manifest[$relative])) {
            throw "Conteúdo copiado diverge da origem: '$relative'."
        }
        if ($relative -in $created) { Write-Host "Criado: $relative" }
        else { Write-Host "Atualizado: $relative" }
    }
    Write-Host ('Implantação concluída. Arquivos criados: {0}; atualizados: {1}; inalterados: {2}; itens removidos: {3}; pastas criadas: {4}.' -f
        $created.Count, $updated.Count, $unchanged.Count, $removed.Count, $createdDirectories.Count)
    Write-Host 'Alterações Lua valem após /reload. TOC novo ou alterado exige reiniciar o jogo.'
    if (Get-Process -Name Wow,WowT,WowB -ErrorAction SilentlyContinue) {
        Write-Warning 'World of Warcraft está aberto. Reinicie o jogo para reconhecer o TOC e a entrada do menu de addons.'
    }
    [pscustomobject]@{ Destination = $destination; Created = $created; Updated = $updated
        Removed = $removed; Unchanged = $unchanged; CreatedDirectories = $createdDirectories }
} catch {
    throw "Falha na implantação de NerdWow: $($_.Exception.Message)"
}
