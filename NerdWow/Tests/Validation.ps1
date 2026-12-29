# Ciclo comum dos executores. Executar no escopo do script chamador.
$nwBase = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..\Validations'))

function Assert-NwPath([string]$Path) {
    $full = [IO.Path]::GetFullPath($Path)
    if ($full -ne $nwBase -and -not $full.StartsWith($nwBase + '\',[StringComparison]::OrdinalIgnoreCase)) { throw "Fora de Validations: $Path" }
    $part = [IO.Path]::GetPathRoot($full)
    foreach ($name in $full.Substring($part.Length).Split('\')) {
        $part = Join-Path $part $name
        if ([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) { throw "Link ou junção: $part" }
    }
}

function Start-Case {
    if ($script:lastCase -eq $script:passed) { return }
    $script:lastCase = $script:passed
    Write-Host "$($script:nw.Suite) | em andamento: caso $($script:passed+1)"
}

function Complete-Case {
    Start-Case
    $script:passed++
    Write-Host "APROVADO $script:passed"
    [IO.File]::AppendAllText($script:nw.Log,"APROVADO $script:passed" + [Environment]::NewLine)
}

function Find-NwRecord([string]$Config) {
    # A documentação fica fora do repositório. A raiz dela vem de documentationPath em Scripts\local.json,
    # arquivo desta máquina. Um clone sem esse arquivo não tem histórico e segue com FULL obrigatório.
    if (-not [IO.File]::Exists($Config)) { return }
    try {
        $local = [IO.File]::ReadAllText($Config) | ConvertFrom-Json
        if (-not $local.PSObject.Properties['documentationPath'] -or -not $local.documentationPath) { throw 'campo ausente' }
        $file = "$($local.documentationPath)\Dev\Regressoes.json"
        if (-not [IO.File]::Exists($file)) { throw "arquivo inexistente em $file" }
        return $file
    } catch { Write-Warning "Histórico de entregas não localizado por documentationPath em ${Config}: $_" }
}

function Resolve-NwLuaDll([string]$LuaDll,[string]$Config) {
    # DLL Lua 5.1 de 64 bits: -LuaDll vence, depois luaDllPath em Scripts\local.json. Sem caminho fixo no repositório.
    $help = "Informe -LuaDll 'X:\...\lua51.dll' (DLL Lua 5.1 de 64 bits, como a do OBS Studio) ou o campo luaDllPath em '$Config'."
    $origin = 'parâmetro -LuaDll'
    if (-not $LuaDll) {
        $origin = 'luaDllPath'
        if (-not [IO.File]::Exists($Config)) { throw "Runtime Lua não configurado: Scripts\local.json não existe. $help" }
        try { $local = [IO.File]::ReadAllText($Config) | ConvertFrom-Json }
        catch { throw "Runtime Lua não configurado: Scripts\local.json ilegível. $help $_" }
        if ($local -and $local.PSObject.Properties['luaDllPath']) { $LuaDll = $local.luaDllPath }
        if (-not $LuaDll) { throw "Runtime Lua não configurado: Scripts\local.json sem o campo luaDllPath. $help" }
    }
    if (-not (Test-Path -LiteralPath $LuaDll -PathType Leaf)) { throw "Runtime Lua não encontrado em '$LuaDll' ($origin). $help" }
    return (Resolve-Path -LiteralPath $LuaDll).ProviderPath
}

function Invoke-NwScript([string]$File,[string[]]$Arguments) {
    # Captura a saída de um script em outro powershell.exe. No Windows PowerShell 5.1, o filho grava e o pai lê na
    # página de código do console. A 850, padrão no Brasil, não tem travessão nem seta e os troca sem erro.
    # O ajuste fica no pai porque o console é compartilhado: feito no filho, vazaria para o terminal do usuário.
    $previous = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $File @Arguments 2>&1
    } finally { [Console]::OutputEncoding = $previous }
}

function Show-NwImpact($Suite) {
    $toc = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\NerdWow.toc'))
    $version = if ($toc -match '(?m)^## Version:\s*(\S+)') { $Matches[1] } else { 'desconhecida' }
    $level = 'classificação não registrada'
    $areas = 'não registradas'
    $state = 'sem base confirmada, FULL obrigatório'
    $file = Find-NwRecord ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..\Scripts\local.json')))
    if ($file) {
        try {
            $record = [IO.File]::ReadAllText($file) | ConvertFrom-Json
            $count = @(@($record.entregas) + $version | Sort-Object -Unique).Count
            $state = "último FULL $($record.base) | $count/$($record.intervalo) | $($record.pendencia)"
            if ($record.atual.versao -eq $version) { $level = $record.atual.classificacao; $areas = $record.atual.areas -join ', ' }
        } catch { $state = 'histórico ilegível, FULL obrigatório'; Write-Warning "Histórico ilegível. Exigido FULL. $_" }
    }
    Write-Host @"
ANÁLISE DE IMPACTO DA ENTREGA
Controle do computador: NÃO | 0 interativos nesta fase | autorização dispensada | computador livre
Selecionado: $Suite | 0 indeterminados | duração sem histórico suficiente
Entrega: $version | $level | escopo desta execução informado em Selecionado
Áreas: $areas
Regressão: $state
Retail PENDENTE: só o usuário inicia /nerdwow autoteste. Usa foco, interface e capturas do jogo até terminar. Não use a sessão durante a rodada.
IMPACTO DOCUMENTAL — Dev/Testes.md, regressões, Processos/Autoteste.md e índices. Sem componente compartilhado externo.
SEGURANÇA $(Get-Date -Format yyyy-MM-dd) — LOW, sem serviço de internet próprio. Auditoria defensiva FULL e recuperação local.
Pentest SOB DEMANDA, sem histórico confirmado. Recuperação de temporários em revisão pelo mantenedor, achados e retestes externos desconhecidos.
"@
}

function Test-NwOutput($Root,$Name) {
    # Saídas declaradas na raiz de cada destino. O leitor e o comparador gravam as próprias.
    if ($Name -in 'fixture','scratch','resultado.txt','prova.png') { return $true }
    if ((Split-Path -Leaf $Root) -notlike 'Retail-*') { return $false }
    if ($Root -eq $images) { return $Name -eq 'mockup' -or $Name -like '*.png' }
    return $Name -match '^(ultimo-relatorio\.(json|md)|entrada\.json|progresso\.json|notas\.json|relatorio\.html|tempos-comparacao\.json)(\.[a-f0-9]{32}\.tmp)?$'
}

function Get-NwInventory($Path) {
    # A limpeza interrompida pode já ter removido a pasta de capturas.
    if ($Path -eq $images -and -not [IO.Directory]::Exists($Path)) { return }
    Assert-NwPath $Path
    foreach ($item in (Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop)) {
        if ($item.FullName -in $owner,$seal) { continue }
        if ($Path -in $build,$images -and -not (Test-NwOutput $Path $item.Name)) {
            throw "Item sem origem declarada: $($item.FullName)"
        }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Link preservado: $($item.FullName)" }
        if ($item.PSIsContainer) {
            Get-NwInventory $item.FullName
            "D $($item.FullName)"
        } else {
            $hash = (Get-FileHash -LiteralPath $item.FullName -ErrorAction Stop).Hash
            "F $hash $($item.FullName)"
        }
    }
}

function Get-NwRoots($Id) {
    if ($Id -cnotmatch '^(Local|Retail)-[a-f0-9]{32}$') { throw 'Identificador de validação inválido' }
    foreach ($kind in 'Build','Capturas') { Join-Path $nwBase "$kind\$Id" }
}

function Remove-NwEntries($Entries) {
    foreach ($entry in $Entries) {
        if ($entry.StartsWith('D ')) {
            $path = $entry.Substring(2)
            Assert-NwPath $path
            [IO.Directory]::Delete($path)
        } else {
            $path = $entry.Substring(67)
            Assert-NwPath $path
            [IO.File]::Delete($path)
        }
    }
}

function Clear-NwRun($Id) {
    $build,$images = Get-NwRoots $Id
    $owner = Join-Path $build '.nerdwow'
    $seal = Join-Path $build '.inventario'
    Assert-NwPath $owner
    try { $lease = [IO.File]::Open($owner,'Open','Read','None') }
    catch [IO.IOException] {
        if (($_.Exception.HResult -band 65535) -ne 32) { throw }
        Write-Host "Execução ativa preservada: $Id"
        return
    }
    try {
        $reader = [IO.StreamReader]::new($lease)
        if ($reader.ReadLine() -cne "NerdWow/1 $Id") { throw 'Origem não comprovada' }
        if (-not [IO.File]::Exists($seal)) {
            # Queda antes do inventário final. A origem vem do conjunto: pasta com GUID, dono
            # sem processo ativo, registro de início desta execução, nomes declarados e
            # criação posterior ao dono. Qualquer divergência preserva tudo.
            $suite = $reader.ReadLine()
            $log = Join-Path $build 'scratch\execucao.txt'
            Assert-NwPath $log
            if (-not [IO.File]::ReadAllText($log).StartsWith("$Id $suite" + [Environment]::NewLine,[StringComparison]::Ordinal)) { throw 'Registro alterado' }
            $born = [IO.File]::GetCreationTimeUtc($owner)
            foreach ($entry in @(Get-NwInventory $images; Get-NwInventory $build)) {
                $path = if ($entry.StartsWith('D ')) { $entry.Substring(2) } else { $entry.Substring(67) }
                if ([IO.File]::GetCreationTimeUtc($path) -lt $born) { throw "Item anterior à execução: $path" }
            }
            Save-NwInventory @{Id=$Id}
        }
        Assert-NwPath $seal
        $expected = @([IO.File]::ReadAllLines($seal))
        $actual = @(Get-NwInventory $images; Get-NwInventory $build)
        # Itens a menos indicam limpeza interrompida. Item novo ou alterado bloqueia a remoção.
        if (@($actual | Where-Object { $expected -cnotcontains $_ }).Count) { throw 'Conteúdo divergente' }
        Remove-NwEntries $actual
        if ([IO.Directory]::Exists($images)) { [IO.Directory]::Delete($images) }
        [IO.File]::Delete($seal)
    } finally { $lease.Dispose() }
    [IO.File]::Delete($owner)
    [IO.Directory]::Delete($build)
    if ((Test-Path -LiteralPath $images) -or (Test-Path -LiteralPath $build)) { throw 'Remoção incompleta' }
    Write-Host "Removidas e verificadas: $build | $images"
}

function Start-NwRun($Suite,[switch]$Retail) {
    Show-NwImpact $Suite
    foreach ($path in $nwBase,"$nwBase\Build","$nwBase\Capturas") {
        [void][IO.Directory]::CreateDirectory($path)
        Assert-NwPath $path
    }
    foreach ($old in (Get-ChildItem -LiteralPath "$nwBase\Build" -Directory -Filter '*-*')) {
        if ($old.Name -cnotmatch '^(Local|Retail)-[a-f0-9]{32}$' -or ($old.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        if (Test-Path -LiteralPath (Join-Path $old.FullName '.nerdwow')) {
            if ($old.Name -like 'Retail-*' -and (Test-Path -LiteralPath (Join-Path $old.FullName 'progresso.json'))) {
                Write-Host "Comparação interrompida preservada para retomada: $($old.FullName)"
                continue
            }
            try { Clear-NwRun $old.Name }
            catch { Write-Warning "Preservada (ativa ou limpeza pendente) $($old.FullName): $_" }
        } elseif (-not (Test-Path -LiteralPath (Join-Path $old.FullName '.revisao'))) {
            Write-Warning "Preservada sem origem comprovada: $($old.FullName)"
        }
    }
    $prefix = if ($Retail) { 'Retail' } else { 'Local' }
    $id = $prefix + '-' + [guid]::NewGuid().ToString('N')
    $build,$images = Get-NwRoots $id
    Write-Host "Origem: $Suite | ID $id | destinos: $build | $images"
    foreach ($path in $build,$images) {
        New-Item -ItemType Directory -Path $path -WhatIf:$false -ErrorAction Stop | Out-Null
        Assert-NwPath $path
    }
    $owner = Join-Path $build '.nerdwow'
    $lease = [IO.File]::Open($owner,'CreateNew','Write','None')
    $bytes = [Text.Encoding]::UTF8.GetBytes("NerdWow/1 $id" + [Environment]::NewLine + $Suite)
    $lease.Write($bytes,0,$bytes.Length)
    $lease.Flush()
    $run = @{ Suite=$Suite; Id=$id; Build=$build; Images=$images; Lease=$lease; Temp=$env:TEMP; Tmp=$env:TMP; Parent=$env:NERDWOW_BUILD }
    $scratch = Join-Path $build 'scratch'
    [void][IO.Directory]::CreateDirectory($scratch)
    $run.Log = Join-Path $scratch 'execucao.txt'
    [IO.File]::WriteAllText($run.Log,"$id $Suite" + [Environment]::NewLine)
    $env:TEMP = $env:TMP = $scratch
    $env:NERDWOW_BUILD = $build
    return $run
}

function Save-NwInventory($Run) {
    $build,$images = Get-NwRoots $Run.Id
    $owner = Join-Path $build '.nerdwow'
    $seal = Join-Path $build '.inventario'
    $entries = @(Get-NwInventory $images; Get-NwInventory $build)
    $stream = [IO.File]::Open($seal,'CreateNew','Write','None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($entries -join [Environment]::NewLine))
        $stream.Write($bytes,0,$bytes.Length)
    } finally { $stream.Dispose() }
}

function Stop-NwRun($Run,[switch]$Retain) {
    $env:TEMP = $Run.Temp
    $env:TMP = $Run.Tmp
    $env:NERDWOW_BUILD = $Run.Parent
    $build = $Run.Build
    $owner = Join-Path $build '.nerdwow'
    $seal = Join-Path $build '.inventario'
    try {
        try {
            if (-not $Retain) { Save-NwInventory $Run }
            else {
                $images = $Run.Images
                $scratch = Join-Path $build 'scratch'
                $entries = @(Get-NwInventory $scratch)
                Remove-NwEntries $entries
                [IO.Directory]::Delete($scratch)
            }
        } finally { $Run.Lease.Dispose() }
        if ($Retain) {
            [IO.File]::Move($owner,(Join-Path $build '.revisao'))
            Write-Host "Evidência retida para revisão: $build | $($Run.Images)"
        } else { Clear-NwRun $Run.Id }
    } catch { Write-Warning "Limpeza pendente em $build e $($Run.Images): $_" }
}

function Assert-NwChild([string]$Path,[switch]$Visual) {
    $parent = $env:NERDWOW_BUILD
    if (-not $parent) { throw 'Destino personalizado exige execução pai isolada.' }
    $id = Split-Path -Leaf $parent
    $build,$images = Get-NwRoots $id
    $full = [IO.Path]::GetFullPath($Path)
    $ok = $full.StartsWith("$build\fixture\",[StringComparison]::OrdinalIgnoreCase) -or $full -eq "$build\fixture"
    if ($Visual -and $full -in $build,$images,"$images\mockup") { $ok = $true }
    if ($build -ne $parent -or -not $ok) {
        throw "Destino fora da execução: $Path"
    }
    Assert-NwPath "$build\.nerdwow"
    while (-not (Test-Path -LiteralPath $full)) { $full = Split-Path -Parent $full }
    Assert-NwPath $full
    # Se o pai morrer, este arquivo aberto impede a limpeza enquanto o filho ainda grava.
    # O sistema o apaga quando o processo termina, mesmo numa queda.
    if (-not (Get-Variable nwChildLease -Scope Global -ErrorAction SilentlyContinue)) {
        $global:nwChildLease = [IO.FileStream]::new("$build\scratch\filho-$PID.lock",[IO.FileMode]::CreateNew,
            [IO.FileAccess]::Write,[IO.FileShare]::None,16,[IO.FileOptions]::DeleteOnClose)
    }
}
