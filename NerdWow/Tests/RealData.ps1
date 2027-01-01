# Dado real não entra em Source, que é público. A verificação roda em toda execução de Run-Tests.ps1, com ou sem -Only.
# O aviso traz só arquivo, linha e tipo: o valor encontrado não vai para o terminal nem para o registro.
# Exemplos fictícios aceitos: reinos 0000, 1234, 5678 e 9999 ou de até dois dígitos, e-mail em domínio reservado
# (example.com, example.org, exemplo.test) e valores de texto com espaço em campos de senha.
$nwRealRules = @(
    @{ Name = 'identificador de personagem'; Pattern = '(?i)Player-(?!(?:\d{1,2}|0000|1234|5678|9999)-)\d+-' }
    @{ Name = 'pasta de conta do WoW'; Pattern = '(?i)WTF[\\/]+Account[\\/]+[^\\/\s"''<>*{}$]+|(?<![\w#])\d{5,}#\d+(?!\w)' }
    @{ Name = 'e-mail'; Pattern = '(?i)[a-z0-9._%+-]+@(?!example\.(?:com|org|net)\b|exemplo\.test\b)[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}' }
    @{ Name = 'caminho de usuário do Windows'; Pattern = '(?i)(?:[a-z]:|/[a-z])[\\/]+Users[\\/]+(?!Public\b|Default\b)[^\\/\s"''<>*{}$%]+' }
    @{ Name = 'chave de acesso'; Pattern = '-----BEGIN [A-Z ]*PRIVATE KEY|\bgh[pousr]_[A-Za-z0-9]{20,}|\bgithub_pat_[A-Za-z0-9_]{20,}|\bsk-[A-Za-z0-9_-]{20,}|\bAKIA[0-9A-Z]{16}\b|\bxox[abprs]-[A-Za-z0-9-]{10,}|\bAIza[0-9A-Za-z_-]{30,}' }
    @{ Name = 'senha ou segredo'; Pattern = '(?i)(?:password|passwd|senha|secret|api[_-]?key|access[_-]?token|auth[_-]?token)["'']?\]?\s*[:=]\s*["''][^"''\s]{6,}["'']' }
)

function Find-NwRealData([string]$Text) {
    foreach ($rule in $nwRealRules) {
        foreach ($match in [regex]::Matches($Text, $rule.Pattern)) {
            [pscustomobject]@{ Kind = $rule.Name; Line = $Text.Substring(0, $match.Index).Split("`n").Count }
        }
    }
}

function Assert-NwNoRealData([string]$Root) {
    # Controle: cada regra precisa acusar a amostra dela e aceitar os exemplos fictícios. As amostras são montadas aqui
    # para este arquivo não conter o que procura.
    $at = [string][char]64
    $bad = [ordered]@{
        'identificador de personagem' = 'Player-' + '3' * 4 + '-0' + 'A' * 7
        'pasta de conta do WoW' = 'WTF\Acc' + 'ount\CONTA' + '1\SavedVariables'
        'e-mail' = 'alguem' + $at + 'provedor.com.br'
        'caminho de usuário do Windows' = 'C:\Us' + 'ers\alguem\Desktop'
        'chave de acesso' = 'gh' + 'p_' + 'a1' * 15
        'senha ou segredo' = 'pass' + 'word="abc' + '12345"'
    }
    foreach ($kind in $bad.Keys) {
        if (@(Find-NwRealData $bad[$kind] | Where-Object Kind -eq $kind).Count -ne 1) { throw "Dado real: a regra '$kind' não acusou a amostra." }
    }
    foreach ($good in 'Player-9999-0000CAFE','Player-1234-ABCDEF01','Player-5678-ABCDEF02','Player-1-AAA','Player-0000-E','WTF/',
        'password="não gravar"','token="ENERGY"',"jogador${at}example.com",'%USERPROFILE%\Documents') {
        if (@(Find-NwRealData $good).Count) { throw "Dado real: exemplo fictício reprovado: $good" }
    }
    $binary = '.tga','.blp','.png','.jpg','.ttf','.otf','.ogg','.mp3'
    $files = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Force | Where-Object {
        $_.FullName -notlike (Join-Path $Root '.git\*') -and $_.Extension -notin $binary })
    $found = @(foreach ($file in $files) {
        foreach ($hit in (Find-NwRealData ([IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)))) {
            '{0}:{1} {2}' -f $file.FullName.Substring($Root.Length + 1), $hit.Line, $hit.Kind
        }
    })
    if ($found.Count) { throw ("Dado real em Source. Troque por um valor fictício:`n  " + ($found -join "`n  ")) }
    Write-Output ('Dado real: {0} arquivos de texto sem identificador, conta, e-mail, caminho, chave ou senha. Seis regras provadas.' -f $files.Count)
}
