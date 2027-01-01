local _, addon = ...
-- Relatório do autoteste: raiz própria NerdWow_SelfTest, esquema 1, separada do diário e do
-- diagnóstico. Lua puro; guarda as três execuções normais mais recentes e uma por tipo de banco,
-- com até 60 falhas e 20 notas cada, textos cortados em limite UTF-8.
-- 0.24.3: MAX_SHOTS 48 → 160. A execução real da 0.24.2 tirou 57 prints e perdeu 9 sem aviso; cada print ocupa cerca
-- de 220 B no SavedVariables (cena, tamanho, tema, variante, hora, retângulo), 160 × 3 execuções ≈ 105 KB. Nada é
-- descartado em silêncio: falhas, notas, temas e prints acima do limite são contados (failuresDropped, notesDropped,
-- themesDropped, shotsDropped) e print perdido reprova a verificação shots_recorded no fim da execução.
-- 0.55.1: MAX_SHOTS 160 → 200. A execução real da 0.55.0 tirou 169 prints (160 gravados e 9 perdidos): as cenas janelas_*
-- da 0.55.0 somaram 24. O limite fica na quantidade real com folga de cerca de 18%, e nenhum print é tirado sem lugar no
-- relatório: writer.ShotRoom é consultado antes do Screenshot(); sem lugar, o print não é tirado e shots_recorded reprova
-- com a cena (shotsRefused). Para o arquivo continuar compacto, Begin reduz os prints das execuções anteriores ao que a
-- limpeza do leitor usa (stamp, at e outcome, cerca de 90 B cada): 200 completos + 2 × 200 reduzidos ≈ 90 KB, menos que
-- os 138 KB de 3 × 160 completos da 0.55.0.
-- 386 capturas no Retail e 12 novas cenas de escrita. A perda continua reprovando.
-- 0.85.0: MAX_SHOTS 420 → 440. Entram 9 prints (acoes_posturas, acoes_posturas_mascote e livro_stance nos três tamanhos)
-- e a previsão vai de 419 a 428. Pior caso do relatório: 440 × 220 B mais 2 × 440 × 90 B, cerca de 176 KB.
local SelfTest = { VERSION = 1, MAX_RUNS = 3, MAX_FAILURES = 60, MAX_NOTES = 20, MAX_THEMES = 12,
    MAX_TEXT = 160, MAX_REGION = 96, MAX_NAME = 48, MAX_SHOTS = 440, MAX_PERFORMANCE = 24 }
addon.SelfTest = SelfTest
-- 0.53.0: "bolsa" (pergaminho) e "bolsa_vendedor" saíram; a aba Bolsas é a cena "bolsas" (quatro exibições e itens_lista).
SelfTest.SCENES = { "conversa", "missao_oferta", "missao_progresso", "missao_conclusao", "vendedor", "bolsas" }
-- 0.19.0: os limites do capítulo Geral (85 a 130) e o padrão.
SelfTest.TEXT_SIZES = { 85, 100, 130 }
-- 0.54.0: peakPercentile: o pico do orçamento é o percentil 95 dos quadros medidos (Dev/Medição-de-desempenho.md,
-- "Critério de pico"); o maior quadro isolado continua no detalhe da verificação.
SelfTest.PERFORMANCE = { seconds=3, settle=.75, average=.2, peak=2, drop=.15, peakPercentile=.95 }
-- Percentil p (0..1) de uma lista de números (cópia ordenada; nil com a lista vazia).
function SelfTest.Percentile(list,p)
    if type(list)~="table" or #list==0 then return nil end
    local sorted={}
    for i,v in ipairs(list) do sorted[i]=v end
    table.sort(sorted)
    return sorted[math.max(1,math.min(#sorted,math.ceil(#sorted*p)))]
end
function SelfTest.PerformanceBudget(average,baseline,cpu,peak,loops)
    local budget=SelfTest.PERFORMANCE
    local passesFps=average>0 and (not baseline or average>=baseline*(1-budget.drop))
    local passesCpu
    if cpu then passesCpu=cpu<=budget.average and peak<=budget.peak end
    return passesFps,passesCpu,loops==0
end
-- 0.55.0: text_floor. Reprova texto abaixo do piso; o corpo da escala ≥ corpo do Menu só se aplica quando a cena tem
-- texto (cantos só com ícones passam: "0 textos" não é falha). texts e small: contagens; body e menu: px físicos.
function SelfTest.TextFloor(texts,small,body,menu)
    if (small or 0)>0 then return false end
    if (texts or 0)==0 then return true end
    return type(body)=="number" and type(menu)=="number" and body>=menu-.01
end
-- 0.55.0: lado clicável de um controle (unidades do quadro): o menor lado da área de clique, com as margens de
-- GetHitRectInsets (negativas aumentam a área além do desenho).
function SelfTest.ClickSide(w,h,left,right,top,bottom)
    local function n(v) return type(v)=="number" and v or 0 end
    return math.min(w-n(left)-n(right),h-n(top)-n(bottom))
end
-- Variantes da preferência bagEnabled: "ligada" (aba Bolsas do NerdWow) e "desligada" (bolsas da Blizzard, cena vendedor).
SelfTest.BAG_VARIANTS = { [true] = "ligada", [false] = "desligada" }
-- Temas (Temas.md; decisão de 12/12/2026, Decisões-confirmadas.md): só o Nerdistórias está aprovado. Toda abertura
-- com print usa esse tema, nos três tamanhos de texto. Os outros seis continuam escolhíveis, aguardando revisão:
-- no cliente, só a geometria do livro (sem print), um por vez, em rodízio de capítulo e tamanho.
SelfTest.THEME_APPROVED = "nerdistorias"
SelfTest.THEMES_PENDING = { "neutral", "quelthalas", "alliance", "horde", "druid", "hunter" }
local STATUS = { running = true, passed = true, failed = true, interrupted = true }
local BANK_KINDS = { banco = true, bando = true, guilda = true }
local SAFE_INTEGER = 9007199254740991

local function validBankKind(kind)
    return kind==nil or BANK_KINDS[kind]==true
end

local function text(value, limit)
    if type(value) ~= "string" then return nil end
    if #value <= limit then return value end
    local stop = limit
    while stop > 0 and value:byte(stop + 1) and value:byte(stop + 1) >= 128 and value:byte(stop + 1) < 192 do stop = stop - 1 end
    return value:sub(1, stop)
end
local function count(value)
    return type(value) == "number" and value >= 0 and value <= SAFE_INTEGER and value == math.floor(value)
end
local function dimension(value)
    return type(value) == "number" and value == value and value >= 0 and value < math.huge
end
local function pixels(rect)
    if type(rect) ~= "table" then return nil end
    for _, key in ipairs({ "left", "top", "width", "height" }) do
        if not count(rect[key]) or rect[key] > 65535 then return nil end
    end
    if rect.width == 0 or rect.height == 0 then return nil end
    return { left = rect.left, top = rect.top, width = rect.width, height = rect.height }
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

-- 0.57.1: linha do tempo dos itens novos (NewItemsAPI). { kind, at, version, stages = { { s, t, game, items, guid,
-- wait, lit, unauth }, ... } }: kind login, reload ou zona; s um dos cinco momentos; t em ms desde a entrada; o resto
-- contagens. Devolve uma cópia limpa ou nil quando algo não vale.
SelfTest.TIMELINE_STAGES = { entrada = true, bag_update = true, pintura = true, ["3s"] = true, abertura = true }
SelfTest.TIMELINE_KINDS = { login = true, reload = true, zona = true }
local TIMELINE_COUNTS = { "t", "game", "items", "guid", "wait", "lit", "unauth" }
function SelfTest.CleanTimeline(value)
    if type(value) ~= "table" or not SelfTest.TIMELINE_KINDS[value.kind] or type(value.stages) ~= "table" then return nil end
    if value.at ~= nil and not count(value.at) then return nil end
    local clean = { kind = value.kind, at = value.at, version = text(value.version, 24), stages = {} }
    local seen = {}
    for index, stage in ipairs(value.stages) do
        if index > 8 or type(stage) ~= "table" or not SelfTest.TIMELINE_STAGES[stage.s] or seen[stage.s] then return nil end
        seen[stage.s] = true
        local row = { s = stage.s }
        for _, key in ipairs(TIMELINE_COUNTS) do
            if not count(stage[key]) then return nil end
            row[key] = stage[key]
        end
        clean.stages[index] = row
    end
    return clean
end

-- Proporção nomeada mais próxima (3% de folga); fora disso, largura por altura com duas casas.
function SelfTest.Ratio(width, height)
    if not dimension(width) or not dimension(height) or height == 0 then return nil end
    local value = width / height
    for _, known in ipairs({ { 4 / 3, "4:3" }, { 16 / 10, "16:10" }, { 16 / 9, "16:9" }, { 21 / 9, "21:9" }, { 32 / 9, "32:9" } }) do
        if math.abs(value - known[1]) / known[1] <= .03 then return known[2] end
    end
    return string.format("%.2f:1", value)
end

-- 0.59.2: escala de referência do autoteste (Processos/Autoteste.md, "Escala de referência"). As referências aprovadas
-- até a 0.59.1 foram feitas com useUiScale 1 e uiScale 0,64 em 3440×1440 (UIParent 5375×2250 unidades); a 0.59.0 rodou
-- com 0,6667 e todas as janelas da conta saíram de 3 a 5 px mais altas. O autoteste aplica esta escala antes das cenas e
-- devolve a do jogador no fim. 0,64 é também o mínimo que o jogo aceita em uiScale.
SelfTest.REFERENCE_UI_SCALE = "0.64"
SelfTest.REFERENCE_SCREEN = { width = 3440, height = 1440 }
-- 0.59.3: e a "Escala da interface" do NerdWow em 80%, o valor do jogador quando as referências foram aprovadas. A 0.59.2
-- aplicava 100% e todas as janelas, cantos, minimapa e notificações saíram 1,25× maiores (132 pares reprovados).
SelfTest.REFERENCE_INTERFACE_SCALE = 80
-- 0.59.3: tamanho padrão (pixels físicos, 3440×1440, uiScale 0,64 e Escala da interface 80%) das janelas da conta nas
-- referências aprovadas; a verificação reference_size confere cada print destas cenas, com 2 px de tolerância.
SelfTest.REFERENCE_SIZES = {
    ["bolsas_por_bolsa/85"] = { 1692, 715 }, ["bolsas_por_bolsa/100"] = { 1990, 713 }, ["bolsas_por_bolsa/130"] = { 2029, 710 },
    ["economia_personagem/85"] = { 1718, 715 }, ["economia_personagem/100"] = { 2021, 713 }, ["economia_personagem/130"] = { 2029, 710 },
    ["colecoes_montarias/85"] = { 1740, 715 }, ["colecoes_montarias/100"] = { 1911, 713 }, ["colecoes_montarias/130"] = { 1911, 710 },
    ["missoes_registro/85"] = { 1740, 715 }, ["missoes_registro/100"] = { 1911, 713 }, ["missoes_registro/130"] = { 1911, 710 },
    ["organizador_aba/85"] = { 1871, 853 }, ["organizador_aba/100"] = { 1871, 853 }, ["organizador_aba/130"] = { 1871, 853 },
}
-- Escala da interface do NerdWow (70–130, inteiro); nil se inválida.
function SelfTest.InterfaceScale(value)
    if type(value) ~= "number" or value ~= value or value < 70 or value > 130 then return nil end
    return math.floor(value + .5)
end
-- Escala numérica com 4 casas (0 < escala ≤ 4); nil se inválida.
function SelfTest.Scale(value)
    if type(value) ~= "number" or value ~= value or value <= 0 or value > 4 then return nil end
    return math.floor(value * 10000 + .5) / 10000
end
-- Guarda da escala do jogador: CVars em texto curto ("0"/"1" e número) e a Escala da interface do NerdWow (70–130).
function SelfTest.CleanUiScale(value)
    if type(value) ~= "table" then return nil end
    local use, scale, nerd = value.useUiScale, value.uiScale, value.interfaceScale
    if type(use) ~= "string" or not use:match("^[01]$") then return nil end
    if type(scale) ~= "string" or #scale > 16 or not tonumber(scale) then return nil end
    if nerd ~= nil and (type(nerd) ~= "number" or nerd < 70 or nerd > 130) then return nil end
    return { useUiScale = use, uiScale = scale, interfaceScale = nerd }
end
-- Regra da Blizzard para o número de Interface: MAJOR, MINOR e PATCH com dois dígitos (12.1.7 → 120107).
function SelfTest.InterfaceFor(version)
    if type(version) ~= "string" then return nil end
    local major, minor, patch = version:match("^(%d+)%.(%d+)%.(%d+)$")
    if not major then return nil end
    minor, patch = tonumber(minor), tonumber(patch)
    if minor > 99 or patch > 99 then return nil end
    return tonumber(major) * 10000 + minor * 100 + patch
end

-- Confere versão do cliente, Interface informada pelo cliente e Interface declarada no TOC.
-- passed = nil quando alguma leitura faltou: a verificação vira nota, não aprovação.
function SelfTest.CompareBuild(clientVersion, clientInterface, tocInterface)
    clientInterface, tocInterface = tonumber(clientInterface), tonumber(tocInterface)
    local expected = SelfTest.InterfaceFor(clientVersion)
    if not clientInterface or not tocInterface then
        return { passed = nil, detail = string.format("cliente %s, Interface do cliente %s, TOC %s",
            tostring(clientVersion), tostring(clientInterface), tostring(tocInterface)) }
    end
    local detail = string.format("cliente %s (Interface %d), TOC %d", tostring(clientVersion), clientInterface, tocInterface)
    if expected and expected ~= clientInterface then detail = detail .. string.format("; regra da versão indica %d", expected) end
    return { passed = clientInterface == tocInterface, detail = detail }
end

local function validRun(run)
    if type(run) ~= "table" or not STATUS[run.status] or type(run.counts) ~= "table"
        or type(run.failures) ~= "table" or type(run.notes) ~= "table" then return false end
    for _, key in ipairs({ "checks", "passed", "failed", "skipped" }) do
        if not count(run.counts[key]) then return false end
    end
    return true
end

-- A lista já está na ordem de gravação, com as mais recentes no início.
local function trimRuns(runs)
    local kept={}
    local total,write=#runs,0
    for _,run in ipairs(runs) do
        local group=run.bankKind or ""
        local limit=run.bankKind and 1 or SelfTest.MAX_RUNS
        local countKept=kept[group] or 0
        if countKept<limit then
            kept[group]=countKept+1
            write=write+1
            runs[write]=run
        end
    end
    for index=write+1,total do runs[index]=nil end
    return total-write
end

-- 0.55.1: prints das execuções anteriores à mais recente ficam só com o que a limpeza do leitor usa
-- (Read-NerdWowSelfTest.ps1 -LimparPrintsAntigos: stamp, at e outcome). Cena, tema, tamanho e retângulo só servem à
-- comparação, que lê apenas a execução mais recente.
local function compactOlderShots(runs)
    for index=2,#runs do
        local shots=runs[index].shots
        if type(shots)=="table" then
            for position,shot in ipairs(shots) do
                if type(shot)=="table" then shots[position]={ stamp = shot.stamp, confirmed = shot.confirmed, at = shot.at, outcome = shot.outcome } end
            end
        end
    end
end

local function handle(root)
    local h = {}
    -- Uma execução gravada como "running" ficou sem fim (reload, queda ou logout no meio).
    for _, run in ipairs(root.runs) do
        if run.status == "running" then run.status = "interrupted"; run.reason = run.reason or "unfinished" end
    end
    function h.Begin(info)
        info = type(info) == "table" and info or {}
        if not validBankKind(info.bankKind) then return nil, "invalid_bank_kind" end
        local run = { status = "running", counts = { checks = 0, passed = 0, failed = 0, skipped = 0 },
            failures = {}, notes = {}, failureGroups = {}, skipGroups = {},
            failuresDropped = 0, notesDropped = 0, themesDropped = 0, shotsDropped = 0, shotsRefused = 0,
            version = text(info.version, 32), clientVersion = text(info.clientVersion, 32), clientBuild = text(info.clientBuild, 32),
            clientInterface = count(info.clientInterface) and info.clientInterface or nil,
            tocInterface = count(info.tocInterface) and info.tocInterface or nil,
            screenWidth = dimension(info.screenWidth) and info.screenWidth or nil,
            screenHeight = dimension(info.screenHeight) and info.screenHeight or nil,
            uiWidth = dimension(info.uiWidth) and info.uiWidth or nil, uiHeight = dimension(info.uiHeight) and info.uiHeight or nil,
            uiScale = dimension(info.uiScale) and info.uiScale or nil,
            startedAt = count(info.startedAt) and info.startedAt or nil,
            taintLog = count(info.taintLog) and info.taintLog or nil,
            sessionContaminated = false, bankKind = info.bankKind }
        run.ratio = SelfTest.Ratio(run.screenWidth, run.screenHeight)
        table.insert(root.runs, 1, run)
        trimRuns(root.runs)
        compactOlderShots(root.runs)
        local writer = {}
        local function entry(input)
            return { scene = text(input.scene, 32), textSize = count(input.textSize) and input.textSize or nil,
                check = text(input.check, 48), region = text(input.region, SelfTest.MAX_REGION),
                detail = text(input.detail, SelfTest.MAX_TEXT), variant = text(input.variant, 16),
                theme = text(input.theme, 16) }
        end
        -- As linhas detalhadas são uma amostra. Os totais incluem também o excedente.
        local failures, skips = {}, {}
        local function accumulate(groups,lookup,input)
            local check = text(input.check,48) or "sem verificação"
            local piece = input.region or input.scene
            if check == "native_unverifiable" and not input.region and type(input.detail) == "string" then
                local frame = input.detail:gsub(" recusado$",""):match("^(.*) %S+$")
                if frame then piece = frame:gsub("%.%x%x%x%x%x%x%x%x%x+%.",".") end
            end
            piece = text(piece,SelfTest.MAX_REGION) or "geral"
            local key = check.."\0"..piece
            local group = lookup[key]
            if not group then
                group = {check=check,piece=piece,count=0}
                groups[#groups+1] = group
                lookup[key] = group
            end
            group.count = group.count + 1
        end
        function writer.Result(input)
            if run.status ~= "running" or type(input) ~= "table" then return false end
            run.counts.checks = run.counts.checks + 1
            if input.passed == true then run.counts.passed = run.counts.passed + 1; return true end
            run.counts.failed = run.counts.failed + 1
            accumulate(run.failureGroups,failures,input)
            if #run.failures < SelfTest.MAX_FAILURES then run.failures[#run.failures + 1] = entry(input)
            else run.failuresDropped = math.min(SAFE_INTEGER, run.failuresDropped + 1) end
            return true
        end
        function writer.JournalEvidence(status)
            if addon.QuestRegister then run.questBytes=addon.QuestRegister.Bytes() end
            if addon.Achievements then run.achievementBytes=addon.Achievements.Bytes() end
            run.journalLoot={bytes=status.bytes,done=status.done,failed=status.failed,
                mounts=status.mounts,appearances=status.appearances}
        end
        function writer.ProfessionEvidence(bytes,recipes)
            if run.status=="running" then run.professionBytes=bytes; run.professionRecipes=recipes end
        end
        -- 0.56.4: tamanho real do conjunto de itens novos já vistos (a execução nunca grava nele).
        function writer.NewItemsEvidence(bytes,keys)
            if run.status=="running" then run.newItemsBytes=bytes; run.newItemsKeys=keys end
        end
        function writer.BankEvidence(lines)
            if run.status~="running" then return end
            run.bankEvidence={}
            for index,line in ipairs(lines) do
                if index>12 then break end
                run.bankEvidence[index]=text(line,SelfTest.MAX_TEXT)
            end
        end
        function writer.NotificationEvidence(line)
            if run.status~="running" then return end
            run.notificationEvidence=run.notificationEvidence or {}
            if #run.notificationEvidence<#SelfTest.TEXT_SIZES then
                run.notificationEvidence[#run.notificationEvidence+1]=text(line,2*SelfTest.MAX_TEXT)
            end
        end
        function writer.Work(work)
            run.work=copy(work)
        end
        function writer.Performance(scene, values, modules, active)
            scene=text(scene,32)
            if run.status~="running" or type(values)~="table" or not scene then return false,"registro de desempenho inválido" end
            run.perf=run.perf or {}
            if #run.perf>=SelfTest.MAX_PERFORMANCE then return false,"limite de "..SelfTest.MAX_PERFORMANCE.." medições" end
            local row={scene}
            -- FPS médio/mínimo ×100, CPU média/pico em microssegundos, quadros, regiões, animações e layouts.
            for i=1,12 do
                local n=values[i]
                if type(n)~="number" or n~=n or n< -1 or n>SAFE_INTEGER then return false,"campo "..i.." inválido" end
                row[i+1]=math.floor(n+.5)
            end
            run.perf[#run.perf+1]=row
            if active then
                run.active=run.active or {}
                run.active[scene]=active
            end
            if modules and #modules>0 then
                run.modules=run.modules or {}
                run.modules[scene]=modules
            end
            return true
        end
        -- Verificação que não pôde ser feita neste cliente/estado: conta como ignorada, com motivo.
        function writer.Skip(input)
            if run.status ~= "running" or type(input) ~= "table" then return false end
            run.counts.skipped = run.counts.skipped + 1
            accumulate(run.skipGroups,skips,input)
            if #run.notes < SelfTest.MAX_NOTES then run.notes[#run.notes + 1] = entry(input)
            else run.notesDropped = math.min(SAFE_INTEGER, run.notesDropped + 1) end
            return true
        end
        -- Temas exercitados nesta execução, sem repetição e na ordem de uso (campo aditivo).
        function writer.Theme(key)
            key = text(key, 16)
            if not key then return false end
            run.themes = run.themes or {}
            for _, seen in ipairs(run.themes) do if seen == key then return true end end
            if #run.themes < SelfTest.MAX_THEMES then run.themes[#run.themes + 1] = key
            else run.themesDropped = math.min(SAFE_INTEGER, run.themesDropped + 1) end
            return true
        end
        -- Print de uma cena (campo aditivo run.shots): stamp é a hora local "MMDDYY_HHMMSS" do pedido, a mesma
        -- do nome WoWScrnShot_<stamp>.jpg que o cliente grava em Screenshots; outcome: ok, failed ou timeout.
        -- rect (aditivo, 0.20.0): retângulo da superfície em pixels da tela, origem no canto superior esquerdo.
        -- 0.55.1: lugar para mais um print, consultado antes do Screenshot(). Sem lugar, conta a recusa (shotsRefused) e
        -- devolve false: o chamador não tira o print, e Finish reprova shots_recorded. Assim nenhum arquivo de print fica
        -- no disco sem registro no relatório.
        function writer.NativeRegistration(source)
            run.nativeRegistration=text(source,SelfTest.MAX_TEXT)
        end
        function writer.StartCaptures()
            run.shotsExpected=0
        end
        function writer.ExpectShot()
            run.shotsExpected=(run.shotsExpected or 0)+1
        end
        function writer.ShotRoom()
            if run.status ~= "running" then return false end
            if #(run.shots or {}) < SelfTest.MAX_SHOTS then return true end
            run.shotsRefused = math.min(SAFE_INTEGER, (run.shotsRefused or 0) + 1)
            return false
        end
        function writer.ConfirmShot(outcome,stamp)
            local shot=run.shots and run.shots[#run.shots]
            if not shot or shot.outcome~="timeout" or run.status~="running" then return end
            shot.confirmed=text(stamp,16)
            if outcome=="ok" and shot.confirmed then shot.outcome="ok"
            elseif outcome=="failed" then shot.outcome="failed" end
        end
        function writer.Shot(input)
            if run.status ~= "running" or type(input) ~= "table" then return false end
            run.shots = run.shots or {}
            local outcome = input.outcome
            if outcome ~= "ok" and outcome ~= "failed" and outcome ~= "timeout" then return false end
            -- Acima do limite o print existe no disco mas não no relatório: conta, e Finish reprova shots_recorded.
            if #run.shots >= SelfTest.MAX_SHOTS then run.shotsDropped = math.min(SAFE_INTEGER, run.shotsDropped + 1); return false end
            -- 0.59.2: a escala do print só é gravada quando difere da escala de referência da execução (run.shotScale),
            -- para o relatório continuar compacto.
            local scale = SelfTest.Scale(input.uiScale)
            if scale and run.shotScale and math.abs(scale - run.shotScale) < .0005 then scale = nil end
            -- 0.59.3: Escala da interface do NerdWow do print, também só quando difere da execução.
            local nerd = SelfTest.InterfaceScale(input.interfaceScale)
            if nerd and nerd == run.shotInterfaceScale then nerd = nil end
            run.shots[#run.shots + 1] = { scene = text(input.scene, 32), textSize = count(input.textSize) and input.textSize or nil,
                theme = text(input.theme, 16), variant = text(input.variant, 16), stamp = text(input.stamp, 16),
                confirmed = text(input.confirmed,16),
                at = count(input.at) and input.at or nil, outcome = outcome, rect = pixels(input.rect), uiScale = scale,
                interfaceScale = nerd }
            return true
        end
        -- 0.59.2: escala da interface em vigor nos prints (UIParent:GetEffectiveScale, 4 casas) e o resultado da escala de
        -- referência: applied (aplicada), same (o jogador já usava) ou refused:<motivo>.
        -- hudBar: topo da barra de micro menu e bolsas da Blizzard (unidades do UIParent), que posiciona o canto direito
        -- e, por ele, a altura padrão das janelas da conta; nil se escondida.
        -- interfaceScale (0.59.3): Escala da interface do NerdWow em vigor nos prints.
        function writer.ShotScale(scale, outcome, hudBar, interfaceScale)
            run.shotScale = SelfTest.Scale(scale)
            run.shotInterfaceScale = SelfTest.InterfaceScale(interfaceScale)
            run.scaleControl = text(outcome, 32)
            run.hudBar = type(hudBar) == "number" and hudBar == hudBar and math.abs(hudBar) < 100000
                and math.floor(hudBar * 10 + .5) / 10 or nil
        end
        function writer.MarkContaminated(at)
            if run.sessionContaminated then return end
            run.sessionContaminated = true
            run.taintStartedAt = count(at) and at or nil
        end
        function writer.EndTaintSession(at, setting)
            if not run.sessionContaminated then return end
            run.taintEndedAt = count(at) and at or nil
            run.taintLogAtExit = count(setting) and setting or nil
        end
        -- applied: valor gravado pelo autoteste na CVar taintLog; outcome: applied, already_on, unreadable ou refused:<motivo>.
        function writer.TaintLogControl(applied, outcome)
            run.taintLogApplied = count(applied) and applied or nil
            run.taintLogControl = text(outcome, 24)
        end
        function writer.Finish(reason, finishedAt)
            if run.status ~= "running" then return run.status end
            -- 0.55.1: shots_recorded sempre registrado: aprovado quando todo print pedido coube no relatório.
            local refused = run.shotsRefused or 0
            if run.shotsDropped > 0 or refused > 0 then
                writer.Result({ passed = false, scene = "autoteste", check = "shots_recorded",
                    detail = run.shotsDropped > 0 and string.format("%d print(s) tirado(s) sem registro no relatório: limite de %d prints por execução",
                        run.shotsDropped, SelfTest.MAX_SHOTS)
                        or string.format("%d print(s) não tirado(s): relatório cheio (limite de %d prints por execução)", refused, SelfTest.MAX_SHOTS) })
            elseif run.shotsExpected and not reason then
                local recorded=#(run.shots or {})
                local refusedByClient,timeouts=0,0
                for _,shot in ipairs(run.shots or {}) do
                    if shot.outcome=="failed" then refusedByClient=refusedByClient+1
                    elseif shot.outcome=="timeout" then timeouts=timeouts+1 end
                end
                local ok=recorded>0 and recorded==run.shotsExpected and refusedByClient==0 and timeouts==0
                local detail=string.format("%d prints previstos, %d registrados, %d recusados, %d sem confirmação. Confira os arquivos com o leitor após /reload.",
                    run.shotsExpected,recorded,refusedByClient,timeouts)
                if run.shotsExpected==0 then detail="Nenhuma captura foi solicitada na rodada visual. Confira o início das cenas." end
                if not ok then run.shotProblem=detail end
                writer.Result({passed=ok,scene="autoteste",check="shots_recorded",detail=detail})
            elseif run.shots and #run.shots > 0 then
                writer.Result({ passed = true, scene = "autoteste", check = "shots_recorded" })
            end
            if addon.Schema then
                local bytes=addon.Schema.Bytes(root.runs)
                while bytes>addon.Schema.BUDGET.SelfTest and #root.runs>1 do
                    bytes=bytes-addon.Schema.Bytes(table.remove(root.runs))-32
                end
            end
            run.reason = text(reason, 48)
            run.finishedAt = count(finishedAt) and finishedAt or nil
            run.status = run.reason and "interrupted" or (run.counts.failed > 0 and "failed" or "passed")
            return run.status
        end
        function writer.Summary() return copy(run) end
        return writer
    end
    function h.Latest() return copy(root.runs[1]) end
    -- Valor original de taintLog guardado até a próxima sessão de interface (campo aditivo da raiz).
    function h.HoldTaintLog(value) if count(value) then root.taintLogRestore = value end end
    function h.HeldTaintLog() return count(root.taintLogRestore) and root.taintLogRestore or nil end
    function h.ReleaseTaintLog(outcome)
        root.taintLogRestore = nil
        if root.runs[1] then root.runs[1].taintLogRestored = text(outcome, 16) end
    end
    -- 0.59.2: escala da interface do jogador guardada enquanto o autoteste usa a escala de referência (campo aditivo
    -- root.uiScaleRestore = { useUiScale, uiScale, interfaceScale }). Uma guarda já existente (queda anterior) mantém o
    -- primeiro original: o valor atual seria o da referência.
    function h.HoldUiScale(value)
        -- Uma guarda ilegível (relatório editado à mão) não prende a escala: é substituída.
        if type(value) ~= "table" or SelfTest.CleanUiScale(root.uiScaleRestore) then return false end
        local clean = SelfTest.CleanUiScale(value)
        if not clean then return false end
        root.uiScaleRestore = clean
        return true
    end
    function h.HeldUiScale() return SelfTest.CleanUiScale(root.uiScaleRestore) end
    function h.ReleaseUiScale(outcome)
        root.uiScaleRestore = nil
        if root.runs[1] then root.runs[1].uiScaleRestored = text(outcome, 16) end
    end
    -- CVars desligadas no instante de um print (0.24.2, Integration/ShotPrivacy.lua): o valor original fica guardado
    -- até voltar (campo aditivo root.shotCVarsRestore = { nome = valor }). Uma CVar já guardada mantém o primeiro
    -- original: se a devolução falhou, o valor atual é o desligado e não pode substituí-lo.
    local function cvarName(name) return type(name) == "string" and #name <= 64 and name:match("^[%w_]+$") ~= nil end
    function h.HoldShotCVar(name, value)
        if not cvarName(name) or type(value) ~= "string" or #value > 32 then return false end
        if type(root.shotCVarsRestore) ~= "table" then root.shotCVarsRestore = {} end
        if root.shotCVarsRestore[name] == nil then root.shotCVarsRestore[name] = value end
        return true
    end
    function h.HeldShotCVars()
        local held = {}
        if type(root.shotCVarsRestore) == "table" then
            for name, value in pairs(root.shotCVarsRestore) do
                if cvarName(name) and type(value) == "string" then held[name] = value end
            end
        end
        return held
    end
    function h.ReleaseShotCVar(name)
        if type(root.shotCVarsRestore) ~= "table" then return end
        root.shotCVarsRestore[name] = nil
        for _ in pairs(root.shotCVarsRestore) do return end
        root.shotCVarsRestore = nil
    end
    -- 0.57.1: linha do tempo dos itens novos na última entrada no mundo (campo aditivo root.newItemsTimeline,
    -- Integration/NewItems.lua). Só contagens; valor inválido é recusado sem escrita.
    function h.SetNewItemsTimeline(value)
        local clean = SelfTest.CleanTimeline(value)
        if not clean then return false end
        root.newItemsTimeline = clean
        return true
    end
    function h.NewItemsTimeline() return SelfTest.CleanTimeline(root.newItemsTimeline) end
    -- Sentinela passivo (campo aditivo root.sentinel); nil se o campo gravado for inválido.
    local sentinel
    function h.Sentinel()
        if sentinel == nil then sentinel = addon.Sentinel.Open(root) or false end
        return sentinel or nil
    end
    function h.Clear()
        local removed = #root.runs
        root.runs = {}
        return removed
    end
    return h
end

-- Raiz válida devolve também a quantidade aparada. Valide a lista inteira antes de alterá-la.
function SelfTest.Open(saved)
    if saved == nil then
        local root = { schemaVersion = SelfTest.VERSION, runs = {} }
        return handle(root), root, nil, 0
    end
    if type(saved) ~= "table" then return nil, saved, "invalid_root" end
    if saved.schemaVersion ~= SelfTest.VERSION then
        return nil, saved, type(saved.schemaVersion) == "number" and saved.schemaVersion > SelfTest.VERSION
            and "unsupported_schema" or "invalid_root"
    end
    if type(saved.runs) ~= "table" then return nil, saved, "invalid_root" end
    local size,total=#saved.runs,0
    for index in pairs(saved.runs) do
        if not count(index) or index<1 or index>size then return nil, saved, "invalid_root" end
        total=total+1
    end
    if total~=size then return nil, saved, "invalid_root" end
    for _,run in ipairs(saved.runs) do
        if not validRun(run) then return nil, saved, "invalid_root" end
        if not validBankKind(run.bankKind) then return nil, saved, "invalid_bank_kind" end
    end
    local trimmed=trimRuns(saved.runs)
    return handle(saved), saved, nil, trimmed
end
