param(
    # Vazio: usa luaDllPath de Scripts\local.json, arquivo desta máquina.
    [string]$LuaDll,
    [string]$PreviewPath,
    [string]$Only
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Validation.ps1"
. "$PSScriptRoot\RealData.ps1"
$LuaDll = Resolve-NwLuaDll $LuaDll ([IO.Path]::GetFullPath("$PSScriptRoot\..\..\..\Scripts\local.json"))
$nw = Start-NwRun 'Lua, fontes, sintaxe e geometria'
try {
if ($PreviewPath) { $PreviewPath = Join-Path $nw.Build 'preview.html' }
$addonRoot = Split-Path -Parent $PSScriptRoot
Assert-NwNoRealData (Split-Path -Parent $addonRoot)
# Verifica cmap Unicode nos TTF reais: a simulação de FontString não renderiza glifos.
function Read-U16([byte[]]$Bytes, [int]$Offset) {
    return [int]$Bytes[$Offset] * 256 + [int]$Bytes[$Offset + 1]
}
function Read-U32([byte[]]$Bytes, [int]$Offset) {
    return [uint64]$Bytes[$Offset] * 16777216 + [uint64]$Bytes[$Offset + 1] * 65536 +
        [uint64]$Bytes[$Offset + 2] * 256 + [uint64]$Bytes[$Offset + 3]
}
function Get-UnicodeGlyph([byte[]]$Bytes, [int]$CodePoint) {
    $cmap = $null
    for ($i = 0; $i -lt (Read-U16 $Bytes 4); $i++) {
        $record = 12 + $i * 16
        if ([Text.Encoding]::ASCII.GetString($Bytes, $record, 4) -eq 'cmap') {
            $cmap = [int](Read-U32 $Bytes ($record + 8))
        }
    }
    if ($null -eq $cmap) { return 0 }
    for ($i = 0; $i -lt (Read-U16 $Bytes ($cmap + 2)); $i++) {
        $record = $cmap + 4 + $i * 8
        $platform = Read-U16 $Bytes $record
        $encoding = Read-U16 $Bytes ($record + 2)
        if ($platform -ne 0 -and -not ($platform -eq 3 -and $encoding -in @(1,10))) { continue }
        $sub = $cmap + [int](Read-U32 $Bytes ($record + 4))
        $format = Read-U16 $Bytes $sub
        if ($format -eq 4) {
            $segments = (Read-U16 $Bytes ($sub + 6)) / 2
            $ends = $sub + 14; $starts = $ends + 2 * $segments + 2
            $deltas = $starts + 2 * $segments; $ranges = $deltas + 2 * $segments
            for ($j = 0; $j -lt $segments; $j++) {
                $first = Read-U16 $Bytes ($starts + 2 * $j); $last = Read-U16 $Bytes ($ends + 2 * $j)
                if ($CodePoint -lt $first -or $CodePoint -gt $last) { continue }
                $delta = Read-U16 $Bytes ($deltas + 2 * $j); $range = Read-U16 $Bytes ($ranges + 2 * $j)
                if ($range -eq 0) { $glyph = ($CodePoint + $delta) % 65536 }
                else {
                    $glyph = Read-U16 $Bytes ($ranges + 2 * $j + $range + 2 * ($CodePoint - $first))
                    if ($glyph -ne 0) { $glyph = ($glyph + $delta) % 65536 }
                }
                if ($glyph -gt 0) { return $glyph }
                break
            }
        } elseif ($format -eq 12) {
            for ($j = 0; $j -lt (Read-U32 $Bytes ($sub + 12)); $j++) {
                $group = $sub + 16 + 12 * $j
                $first = Read-U32 $Bytes $group; $last = Read-U32 $Bytes ($group + 4)
                if ($CodePoint -ge $first -and $CodePoint -le $last) {
                    $glyph = (Read-U32 $Bytes ($group + 8)) + $CodePoint - $first
                    if ($glyph -gt 0) { return $glyph }
                }
            }
        }
    }
    return 0
}
# Glifos do português e da pontuação usada nos textos: acentos, til, cedilha, aspas curvas,
# travessão, meia-risca, reticências, ponto médio e o sinal de multiplicação.
$required = @(0xD7, 0xB7, 0x2014, 0x2013, 0x2026, 0x201C, 0x201D, 0x2018, 0x2019) +
    @([int[]][char[]]'áéíóúâêôãõàçÁÉÍÓÚÂÊÔÃÕÀÇ')
foreach ($name in @('NotoSans-Regular','NotoSans-Italic','NotoSans-Medium','NotoSans-SemiBold','NotoSans-Bold')) {
    $fontBytes = [IO.File]::ReadAllBytes((Join-Path $addonRoot ('Fonts\' + $name + '.ttf')))
    foreach ($codePoint in $required) {
        if ((Get-UnicodeGlyph $fontBytes $codePoint) -eq 0) { throw ('Fonte sem U+{0:X4}: {1}' -f $codePoint, $name) }
    }
}
Write-Output ('Fontes: {0} glifos do português e da pontuação confirmados nos cinco TTF da Noto Sans (cmap Unicode, glifo diferente de .notdef).' -f $required.Count)
# Todo texto fixo do addon (Locales e textos montados no código): cada caractere das strings Lua fora de Tests\ precisa
# existir nas cinco fontes embutidas; o cliente mostra "�" no lugar de um glifo ausente. Comentários não contam.
function Get-LuaStringCodePoints([string]$Source) {
    $points = New-Object 'Collections.Generic.HashSet[int]'
    $lexer = '--\[(=*)\[[\s\S]*?\]\1\]|--[^\n]*|\[(=*)\[([\s\S]*?)\]\2\]|"((?:\\[\s\S]|[^"\\\n])*)"|''((?:\\[\s\S]|[^''\\\n])*)'''
    foreach ($match in [regex]::Matches($Source, $lexer)) {
        $long = $match.Groups[3]; $double = $match.Groups[4]; $single = $match.Groups[5]
        $body = if ($long.Success) { $long.Value } elseif ($double.Success) { $double.Value } elseif ($single.Success) { $single.Value } else { continue }
        if (-not $long.Success) {
            # Escapes decimais (\226\134\145) viram os bytes UTF-8 que o cliente recebe; os demais escapes são ASCII.
            $bytes = New-Object 'Collections.Generic.List[byte]'
            foreach ($piece in [regex]::Matches($body, '\\(\d{1,3})|\\[\s\S]|[^\\]+')) {
                if ($piece.Groups[1].Success) { $bytes.Add([byte][int]$piece.Groups[1].Value) }
                elseif ($piece.Value.StartsWith('\')) { $bytes.Add(32) }
                else { $bytes.AddRange([Text.Encoding]::UTF8.GetBytes($piece.Value)) }
            }
            $body = [Text.Encoding]::UTF8.GetString($bytes.ToArray())
        }
        for ($i = 0; $i -lt $body.Length; $i++) {
            $point = [char]::ConvertToUtf32($body, $i)
            if ($point -gt 0xFFFF) { $i++ }
            if ($point -ge 0x20 -and $point -ne 0x7F) { [void]$points.Add($point) }
        }
    }
    return ,$points
}
$fontFiles = @{}
foreach ($name in @('NotoSans-Regular','NotoSans-Italic','NotoSans-Medium','NotoSans-SemiBold','NotoSans-Bold')) {
    $fontFiles[$name] = [IO.File]::ReadAllBytes((Join-Path $addonRoot ('Fonts\' + $name + '.ttf')))
}
$textPoints = @{}
foreach ($file in @(Get-ChildItem -LiteralPath $addonRoot -Filter '*.lua' -Recurse -File | Where-Object { $_.FullName -notlike (Join-Path $addonRoot 'Tests\*') })) {
    $relative = $file.FullName.Substring($addonRoot.Length + 1)
    foreach ($point in (Get-LuaStringCodePoints ([IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)))) {
        if (-not $textPoints.ContainsKey($point)) { $textPoints[$point] = New-Object 'Collections.Generic.List[string]' }
        if (-not $textPoints[$point].Contains($relative)) { $textPoints[$point].Add($relative) }
    }
}
$missing = @()
foreach ($point in ($textPoints.Keys | Sort-Object)) {
    $without = @($fontFiles.Keys | Sort-Object | Where-Object { (Get-UnicodeGlyph $fontFiles[$_] $point) -eq 0 })
    if ($without.Count -gt 0) {
        $missing += ('U+{0:X4} "{1}" em {2} (sem glifo em {3})' -f $point, [char]::ConvertFromUtf32($point), ($textPoints[$point] -join ', '), ($without -join ', '))
    }
}
if ($missing.Count -gt 0) { throw ("Texto do addon com caractere ausente nas fontes embutidas:`n  " + ($missing -join "`n  ")) }
Write-Output ('Fontes: {0} caracteres distintos do texto fixo do addon (strings Lua fora de Tests) confirmados nas cinco fontes.' -f $textPoints.Count)
if (-not [Environment]::Is64BitProcess) {
    throw 'Execute com PowerShell de 64 bits e uma DLL Lua 5.1 de 64 bits.'
}

# Harness de desenvolvimento: o addon não depende desta DLL nem deste script.
if (-not ('NerdWowLuaHost' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NerdWowLuaHost {
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    public delegate int Progress(IntPtr state);
    public static readonly Progress Callback = PrintCase;
    static int PrintCase(IntPtr state) {
        UIntPtr size;
        IntPtr p = lua_tolstring(state,1,out size);
        byte[] bytes = new byte[(int)size.ToUInt32()];
        Marshal.Copy(p,bytes,0,bytes.Length);
        Console.WriteLine(System.Text.Encoding.UTF8.GetString(bytes));
        return 0;
    }
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern void lua_pushcclosure(IntPtr state,Progress callback,int upvalues);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern void lua_setfield(IntPtr state,int index,string key);
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern IntPtr LoadLibraryW(string path);
    [DllImport("kernel32.dll")]
    public static extern bool FreeLibrary(IntPtr module);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern IntPtr luaL_newstate();
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern void luaL_openlibs(IntPtr state);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern int luaL_loadbuffer(IntPtr state, byte[] buffer, UIntPtr size, string name);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern int lua_pcall(IntPtr state, int nargs, int nresults, int errorFunction);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern IntPtr lua_tolstring(IntPtr state, int index, out UIntPtr size);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern void lua_settop(IntPtr state, int index);
    [DllImport("lua51.dll", CallingConvention=CallingConvention.Cdecl)]
    public static extern void lua_close(IntPtr state);
}
'@
}

function Get-LuaString([string]$Value) {
    $equals = '='
    while ($Value.Contains(']' + $equals + ']')) { $equals += '=' }
    return '[' + $equals + '[' + $Value + ']' + $equals + ']'
}

function Get-LuaResult([IntPtr]$State) {
    $length = [UIntPtr]::Zero
    $pointer = [NerdWowLuaHost]::lua_tolstring($State, -1, [ref]$length)
    if ($pointer -eq [IntPtr]::Zero) { return '(sem mensagem Lua)' }
    $buffer = New-Object byte[] ([int]$length.ToUInt64())
    [Runtime.InteropServices.Marshal]::Copy($pointer, $buffer, 0, $buffer.Length)
    return [Text.Encoding]::UTF8.GetString($buffer)
}

$library = [NerdWowLuaHost]::LoadLibraryW((Resolve-Path -LiteralPath $LuaDll).Path)
if ($library -eq [IntPtr]::Zero) { throw 'Falha ao carregar a DLL Lua 5.1 informada.' }
$state = [IntPtr]::Zero
try {
    $state = [NerdWowLuaHost]::luaL_newstate()
    if ($state -eq [IntPtr]::Zero) { throw 'Falha ao criar o estado Lua.' }
    [NerdWowLuaHost]::luaL_openlibs($state)
    [NerdWowLuaHost]::lua_pushcclosure($state,[NerdWowLuaHost]::Callback,0)
    [NerdWowLuaHost]::lua_setfield($state,-10002,'nwProgress')
    $script = New-Object Text.StringBuilder
    [void]$script.AppendLine('local sources = {}')
    foreach ($folder in 'Art', 'Fonts') {
        foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $addonRoot $folder) -File -Recurse)) {
            $asset = $file.FullName.Substring($addonRoot.Length + 1).Replace('\','/')
            [void]$script.AppendLine(('sources[ ' + (Get-LuaString $asset) + ' ] = true'))
        }
    }
    $files = @(Get-ChildItem -LiteralPath $addonRoot -Filter '*.lua' -Recurse -File | Sort-Object FullName)
    foreach ($file in $files) {
        $relative = $file.FullName.Substring($addonRoot.Length + 1).Replace('\', '/')
        $source = [IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)
        $bytes = [Text.Encoding]::UTF8.GetBytes($source)
        $result = [NerdWowLuaHost]::luaL_loadbuffer($state, $bytes, [UIntPtr]::new([uint64]$bytes.Length), $relative)
        if ($result -ne 0) { throw ('Sintaxe: ' + (Get-LuaResult $state)) }
        [NerdWowLuaHost]::lua_settop($state, 0)
        [void]$script.AppendLine(('sources[ ' + (Get-LuaString $relative) + ' ] = ' + (Get-LuaString $source)))
    }
    Write-Output ('Sintaxe aprovada: {0} arquivos Lua.' -f $files.Count)
    # 0.25.0: Bindings.xml (lido pelo cliente na raiz do addon): XML bem formado e texto entregue ao Run.lua.
    $bindingsPath = Join-Path $addonRoot 'Bindings.xml'
    if (Test-Path -LiteralPath $bindingsPath -PathType Leaf) {
        $bindingsText = [IO.File]::ReadAllText($bindingsPath, [Text.Encoding]::UTF8)
        try { $null = [xml]$bindingsText } catch { throw ('Bindings.xml malformado: ' + $_.Exception.Message) }
        [void]$script.AppendLine(('sources[ "Bindings.xml" ] = ' + (Get-LuaString $bindingsText)))
    }
    $toc = [IO.File]::ReadAllText((Join-Path $addonRoot 'NerdWow.toc'), [Text.Encoding]::UTF8)
    [void]$script.AppendLine(('local toc = ' + (Get-LuaString $toc)))
    $previewFonts = if ($PreviewPath) { Get-LuaString ((Join-Path $addonRoot 'Fonts').Replace('\','/')) } else { 'nil' }
    [void]$script.AppendLine(('return assert(loadstring(sources["Tests/Run.lua"], "Tests/Run.lua"))(sources, toc, '+$previewFonts+', '+(Get-LuaString $Only)+')'))
    $suite = [Text.Encoding]::UTF8.GetBytes($script.ToString())
    $result = [NerdWowLuaHost]::luaL_loadbuffer($state, $suite, [UIntPtr]::new([uint64]$suite.Length), 'NerdWow tests')
    if ($result -eq 0) { $result = [NerdWowLuaHost]::lua_pcall($state, 0, 1, 0) }
    $message = Get-LuaResult $state
    if ($result -ne 0) { throw $message }
    if ($PreviewPath) {
        $marker="`n<!--NERDWOW_PREVIEW-->`n"
        $split=$message.IndexOf($marker,[StringComparison]::Ordinal)
        if ($split -lt 0) { throw 'Prévia não produzida.' }
        [IO.File]::WriteAllText([IO.Path]::GetFullPath($PreviewPath),$message.Substring($split+$marker.Length),[Text.UTF8Encoding]::new($false))
        $message=$message.Substring(0,$split)
    }
    [IO.File]::AppendAllText($nw.Log,$message)
    Write-Output $message
} finally {
    if ($state -ne [IntPtr]::Zero) { [NerdWowLuaHost]::lua_close($state) }
    [void][NerdWowLuaHost]::FreeLibrary($library)
}
} finally { Stop-NwRun $nw -Retain:([bool]$PreviewPath) }
