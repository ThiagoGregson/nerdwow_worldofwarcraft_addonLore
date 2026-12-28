local _,addon=...
-- Privacidade dos prints do autoteste (0.24.2, Dev/Ambiente-e-Validação.md). O print é da tela inteira: além da cena
-- de exemplo, ele pegaria o chat real e os nomes de outros jogadores. No instante de cada print, este módulo esconde
-- tudo o que pode mostrar nome ou fala de outro jogador e, logo depois, devolve cada coisa ao estado anterior.
--
-- Como esconde (código da Blizzard 12.1.7.71423 conferido):
--   * Quadros: só SetAlpha(0), sem Hide, sem reparent e sem âncora. Nenhum dos quadros abaixo redefine SetAlpha em Lua
--     (só ItemButtonMixin, PowerDependencyLineMixin e o HANDLE do ambiente restrito redefinem), então a chamada é o
--     método C do quadro: não executa código da Blizzard nem grava valor Lua nele, e não contamina. O alfa não é
--     restrito fora de combate, e o autoteste nunca roda em combate.
--   * Nomes sobre a cabeça, placas e balões de fala: pelas CVars do próprio jogo (Blizzard_SettingsDefinitions_Frame,
--     Nameplates.lua e Interface.lua), com C_CVar.SetCVar e releitura. As CVars ficam gravadas pelo jogo: o valor
--     original vai antes para NerdWow_SelfTest (HoldShotCVars) e volta no próximo login se o jogo fechar no meio.
--   * Nada aqui roda em combate: Hide recusa com "combat".
--   * 0.26.1: o próprio chat da Blizzard regrava o alfa das abas no meio do print (FCFTab_UpdateAlpha e o desvanecimento
--     de FloatingChatFrame.lua ao chegar mensagem, que chamam tab:SetAlpha). Cada quadro escondido ganha uma vez um
--     hooksecurefunc(quadro, "SetAlpha"): pós-gancho seguro, que não muda a chamada da Blizzard nem contamina. Ele só
--     age com um print em andamento: guarda o alfa que o chat pediu e reaplica o zero. Fora do print não faz nada; no
--     fim, o quadro volta ao último alfa que o chat pediu (ou ao de antes, se nada mudou).
--   * 0.28.0: o cliente guarda o alfa em passos de 1/255 (SetAlpha(.3) lê .298). O alfa que o chat pede no meio de um
--     desvanecimento (UIFrameFadeIn ao chegar mensagem: .2734…) não cai num passo; a conferência da devolução aceita a
--     diferença de um passo. Era o "não voltou: ChatFrame1Tab" do print conversa em 130%: o valor voltava certo, só o
--     arredondamento do cliente reprovava. Os alfas fixos do chat (.2, .4, .6, 1) caem exatos e por isso passavam.
local P={}
addon.ShotPrivacy=P
P.ALPHA_STEP=1/255+1e-6

-- CVars da 12.1.7 que mostram nome ou fala de outro jogador. UnitNameGuildTitle e UnitNamePlayerPVPTitle não existem
-- no código da 12.1.7. CVar que o cliente não conhece (GetCVar nil) é pulada e anotada.
P.CVARS={
    "UnitNameFriendlyPlayerName",   -- nome de jogador aliado sobre a cabeça
    "UnitNameEnemyPlayerName",      -- nome de jogador inimigo sobre a cabeça
    "UnitNameFriendlyMinionName",   -- servos de jogador aliado (o nome pode trazer o do dono)
    "UnitNameEnemyMinionName",      -- servos de jogador inimigo
    "UnitNamePlayerGuild",          -- guilda sob o nome do jogador
    "UnitNameFriendlyPetName",      -- mascotes: o nome é escolhido pelo jogador (Blizzard_Commentator, Mainline)
    "UnitNameEnemyPetName",
    "UnitNameFriendlyGuardianName", -- guardiões e totens de jogador
    "UnitNameEnemyGuardianName",
    "UnitNameFriendlyTotemName",
    "UnitNameEnemyTotemName",
    "nameplateShowFriendlyPlayers", -- placas de jogadores aliados
    "nameplateShowEnemies",         -- placas de inimigos (inclui jogadores)
    "chatBubbles",                  -- balões de fala (dizer e gritar)
    "chatBubblesParty",             -- balões do grupo
}
P.OFF="0"
-- Chat da Blizzard além das janelas de CHAT_FRAMES (janela, aba e caixa de digitação de cada uma).
P.CHAT={"GeneralDockManager","ChatFrameMenuButton","ChatFrameChannelButton","QuickJoinToastButton","ChatAlertFrame"}
-- Mensagens na tela que podem trazer nome ou fala de outro jogador (aviso de raide, emotes de chefe, erros do sistema).
P.MESSAGES={"RaidWarningFrame","RaidBossEmoteFrame","UIErrorsFrame"}
-- Grupo, raide e arena: quando visíveis, mostram os outros jogadores do grupo.
P.GROUP={"PartyFrame","CompactPartyFrame","CompactRaidFrameContainer","CompactArenaFrame"}
-- Janelas da Blizzard deixadas abertas que listam outros jogadores (amigos, comunidades e guilda, Localizador, canais,
-- inspeção, troca, correio, calendário e placar JxJ): escondidas só quando abertas.
P.PANELS={"FriendsFrame","CommunitiesFrame","PVEFrame","ChannelFrame","InspectFrame","TradeFrame","MailFrame","CalendarFrame",
    "PVPMatchScoreboard","PVPMatchResults"}
-- Isolamento (0.46.1): janelas da Blizzard deixadas abertas que cobririam a cena. Não são de privacidade; usam a
-- mesma sessão (só alfa, devolvido no Restore). As bolsas da Blizzard ficam de fora: são a peça da cena do vendedor.
P.WINDOWS={"CharacterFrame","PlayerSpellsFrame","SpellBookFrame","ProfessionsBookFrame","ProfessionsFrame",
    "CollectionsJournal","EncounterJournal","AchievementFrame","WorldMapFrame","GameMenuFrame","SettingsPanel",
    "AddonList","HelpFrame","QuestLogPopupDetailFrame","WeeklyRewardsFrame","ItemInteractionFrame"}
-- Alvo e foco: escondidos quando a unidade (ou o alvo dela) é outro jogador, ou quando não dá para saber.
-- 0.70.0: a janela do alvo do NerdWow segue a mesma regra. Com um exemplo do autoteste ela não mostra ninguém real.
P.UNITS={{frame="TargetFrame",units={"target","targettarget"}},
    {frame="NerdWowTargetFrame",units={"target"},extra=function()
        local s=addon.TargetFrameUI and addon.TargetFrameUI.Surface()
        return s and s.extras and s.extras.active and "targettarget"
    end,sample=function()
        local s=addon.TargetFrameUI and addon.TargetFrameUI.Surface(); return s~=nil and s.fixture~=nil end},
    {frame="FocusFrame",units={"focus","focustarget"}}}
-- 0.55.1: dicas (tooltips) da Blizzard. Entram em toda sessão, abertas ou não: o print conversa 85 da 0.55.0 reprovou
-- shot_private com "visível: GameTooltip" porque a dica se abriu depois de esconder (o mouse parado sobre um botão da
-- cena), ficou fora da sessão, e o cliente devolve o alfa ao mostrar uma dica. Settle reaplica o zero logo antes da
-- conferência e do print, na mesma execução, sem chamar Hide nem OnHide da dica (que contaminariam o GameTooltip).
P.TOOLTIPS={"GameTooltip","ItemRefTooltip","ShoppingTooltip1","ShoppingTooltip2","ItemRefShoppingTooltip1",
    "ItemRefShoppingTooltip2","EmbeddedItemTooltip"}
-- Pilha de notificações do NerdWow: cartões reais podem ter sussurro e convite. Fica visível só nas cenas dela, em
-- que o autoteste segura os avisos reais (NotificationsUI.HoldReal) e mostra só amostras fictícias.
P.OWN="NerdWowNotifications"

local function G(name) return rawget(_G,name) end
local function plain(value)
    local secret=G("issecretvalue")
    if type(secret)=="function" and secret(value) then return nil end
    return value
end
local function call(object,method,...)
    if type(object)~="table" or type(object[method])~="function" then return nil end
    local ok,value=pcall(object[method],object,...)
    if ok then return plain(value) end
end
local function combat()
    local f=G("InCombatLockdown")
    return type(f)=="function" and f()==true
end
local function readCVar(name)
    local cvars=G("C_CVar")
    if type(cvars)~="table" or type(cvars.GetCVar)~="function" then return nil end
    local ok,value=pcall(cvars.GetCVar,name)
    value=ok and plain(value) or nil
    return type(value)=="string" and value or (type(value)=="number" and tostring(value)) or nil
end
local function writeCVar(name,value)
    local cvars=G("C_CVar")
    if type(cvars)~="table" or type(cvars.SetCVar)~="function" then return false end
    if not pcall(cvars.SetCVar,name,value) then return false end
    return readCVar(name)==value
end

-- Janelas de chat: CHAT_FRAMES traz também as temporárias (sussurro em janela própria); sem ela, as dez fixas.
local function chatNames()
    local names,seen={},{}
    local function add(name) if type(name)=="string" and not seen[name] then seen[name]=true; names[#names+1]=name end end
    local list=G("CHAT_FRAMES")
    if type(list)=="table" then for _,name in ipairs(list) do add(name) end end
    local max=tonumber(G("NUM_CHAT_WINDOWS")) or 10
    for index=1,max do add("ChatFrame"..index) end
    local result={}
    for _,name in ipairs(names) do
        result[#result+1]=name; result[#result+1]=name.."Tab"; result[#result+1]=name.."EditBox"
    end
    for _,name in ipairs(P.CHAT) do result[#result+1]=name end
    return result
end
P.ChatNames=chatNames

local function otherPlayer(unit)
    local exists=G("UnitExists")
    if type(exists)~="function" then return false end
    local ok,there=pcall(exists,unit)
    there=ok and plain(there)
    if there==false then return false end
    if there~=true then return true end -- sem saber: esconde
    local isPlayer,isUnit=G("UnitIsPlayer"),G("UnitIsUnit")
    local okPlayer,player=pcall(isPlayer or function() return nil end,unit)
    player=okPlayer and plain(player)
    if player==false then return false end
    if player~=true then return true end
    local okSelf,self=pcall(isUnit or function() return nil end,unit,"player")
    self=okSelf and plain(self)
    return self~=true
end

-- O que será escondido agora: { name, frame }. options.keepOwn: não esconde a pilha de notificações.
local function targets(options)
    local list,seen={},{}
    -- Um quadro só entra uma vez: o segundo registro guardaria o alfa zero como original e o quadro não voltaria.
    local function add(name,frame)
        frame=frame or G(name)
        if type(frame)=="table" and not seen[frame] and type(frame.SetAlpha)=="function" and type(frame.GetAlpha)=="function" then
            seen[frame]=true
            list[#list+1]={name=name,frame=frame}
        end
    end
    for _,name in ipairs(chatNames()) do add(name) end
    for _,name in ipairs(P.MESSAGES) do add(name) end
    for _,name in ipairs(P.GROUP) do if call(G(name),"IsShown")==true then add(name) end end
    for _,name in ipairs(P.PANELS) do if call(G(name),"IsShown")==true then add(name) end end
    for _,name in ipairs(P.WINDOWS) do if call(G(name),"IsShown")==true then add(name) end end
    local chat=addon.ChatUI
    if chat and not chat.Fixture() then add(chat.ROOT) end
    local overview=addon.ProfessionWindow
    if overview and overview.IsShown() and not overview.Fixture() then add(overview.ROOT) end
    if options and options.hideTracker then
        -- A barra vertical do jogo também pode desenhar doze casas vazias nesta margem.
        for _,name in ipairs({"MultiBarRight","MultiBarLeft","MultiBar5","MultiBar6","MultiBar7"}) do add(name) end
        local tracker=G("ObjectiveTrackerFrame")
        add("ObjectiveTrackerFrame",tracker)
        -- Os botões de margem do rastreador são reutilizados pelo pool da Blizzard. O alfa do pai
        -- sozinho pode deixar a textura normal do botão visível. Guarde também o alfa de cada região.
        local visited={}
        local function trackerButtons(frame)
            if not frame or visited[frame] or type(frame.GetChildren)~="function"
                or (type(frame.IsForbidden)=="function" and frame:IsForbidden()) then return end
            visited[frame]=true
            for _,child in ipairs({frame:GetChildren()}) do
                -- O nome do template XML nem sempre é exposto no objeto reciclado.
                if call(child,"IsForbidden")~=true and (call(child,"IsObjectType","Button")==true
                    or child.template=="QuestObjectiveItemButtonTemplate" or child.template=="QuestObjectiveFindGroupButtonTemplate") then
                    add("ObjectiveTracker.RightEdgeButton",child)
                    if type(child.GetRegions)=="function" then
                        for _,region in ipairs({child:GetRegions()}) do add("ObjectiveTracker.RightEdgeRegion",region) end
                    end
                end
                trackerButtons(child)
            end
        end
        trackerButtons(tracker)
        for _,name in ipairs({"QuestObjectiveTracker","CampaignQuestObjectiveTracker","WorldQuestObjectiveTracker","BonusObjectiveTracker"}) do
            add(name)
            trackerButtons(G(name))
        end
    end
    -- O quadro do personagem atravessa o vidro do livro em algumas posições do Modo de Edição.
    if options and options.book then add("PlayerFrame") end
    if options and options.banks then
        add("NerdWowBankOrganizer")
        add("NerdWowAccountItems")
    end
    for _,name in ipairs(P.TOOLTIPS) do add(name) end
    for _,entry in ipairs(P.UNITS) do
        local frame=G(entry.frame)
        if call(frame,"IsShown")==true and not (entry.sample and entry.sample()) then
            local show=false
            for _,unit in ipairs(entry.units) do if otherPlayer(unit) then show=true end end
            if not show and entry.extra then
                local unit=entry.extra()
                show=unit and otherPlayer(unit)
            end
            if show then add(entry.frame,frame) end
        end
    end
    -- Popups da Blizzard (convite "X convida você", "pronto?"): só leitura da lista dos visíveis.
    local each=G("StaticPopup_ForEachShownDialog")
    if type(each)=="function" then
        local index=0
        pcall(each,function(dialog) index=index+1; add("StaticPopup#"..index,dialog) end)
    end
    for _,name in ipairs({"ReadyCheckFrame","GroupLootHistoryFrame"}) do if call(G(name),"IsShown")==true then add(name) end end
    return list
end

-- Print em andamento (sessão de Hide até Restore) e quadros que já têm o pós-gancho de SetAlpha.
local active
local guarded=setmetatable({},{__mode="k"})
local function keepHidden(frame,name)
    -- O quadro de mensagens não recebe pós-gancho nem substituição de método.
    -- Settle verifica o alfa de novo no mesmo passo da captura.
    if name:match("^ChatFrame%d+$") or frame==G("DEFAULT_CHAT_FRAME") then return end
    if guarded[frame] then return end
    local hook=G("hooksecurefunc")
    if type(hook)~="function" then return end
    local ok=pcall(hook,frame,"SetAlpha",addon.Performance.Wrap("ShotPrivacy.hook.SetAlpha",function(self,value)
        local s=active
        local entry=s and s.byFrame[self]
        if not entry or entry.forcing then return end
        value=plain(value)
        if type(value)=="number" then entry.wanted=value end
        if value~=0 then
            entry.forcing=true
            pcall(self.SetAlpha,self,0)
            entry.forcing=false
            s.reapplied=(s.reapplied or 0)+1
        end
    end))
    if ok then guarded[frame]=true end
end

-- Esconde. Devolve a sessão (para Check e Restore) ou nil e o motivo. store = handle de NerdWow_SelfTest (guarda as
-- CVars originais antes de mudar). Uma CVar já guardada e não devolvida (queda anterior) mantém o original antigo.
function P.Hide(store,options)
    if combat() then return nil,"combat" end
    local s={frames={},cvars={},unknown={},refused={},byFrame={}}
    for _,name in ipairs(P.CVARS) do
        local value=readCVar(name)
        if value==nil then s.unknown[#s.unknown+1]=name
        elseif value~=P.OFF then
            if store and store.HoldShotCVar then store.HoldShotCVar(name,value) end
            s.cvars[#s.cvars+1]={name=name,value=value}
            if not writeCVar(name,P.OFF) then s.refused[#s.refused+1]=name end
        end
    end
    for _,entry in ipairs(targets(options)) do
        local alpha=call(entry.frame,"GetAlpha")
        if type(alpha)=="number" then
            local item={name=entry.name,frame=entry.frame,alpha=alpha}
            s.frames[#s.frames+1]=item; s.byFrame[entry.frame]=item
            keepHidden(entry.frame,entry.name)
            pcall(entry.frame.SetAlpha,entry.frame,0)
        end
    end
    active=s
    -- A pilha regrava o próprio alfa a cada leiaute: esconde pelo estado dela, que o leiaute respeita.
    local own=addon.NotificationsUI
    if not (options and options.keepOwn) and own and own.SetShotHidden and G(P.OWN) then
        own.SetShotHidden(true); s.own=G(P.OWN)
    end
    s.options=options
    return s
end

-- 0.55.1: logo antes de Check e do print, na mesma execução (nenhum evento do mouse entra entre eles): o que surgiu
-- depois do Hide (dica aberta pelo mouse, popup) entra na sessão com o alfa de agora, e todo quadro da sessão que voltou
-- a aparecer (o cliente devolve o alfa ao mostrar uma dica) volta ao zero. O zero daqui não conta como alfa pedido pela
-- Blizzard (forcing): no Restore, cada quadro volta ao alfa de antes. Devolve quantos quadros precisaram do zero.
function P.Settle(s)
    if type(s)~="table" or s.restored then return 0 end
    local count=0
    for _,entry in ipairs(targets(s.options)) do
        local item=s.byFrame[entry.frame]
        if not item then
            local alpha=call(entry.frame,"GetAlpha")
            if type(alpha)=="number" then
                item={name=entry.name,frame=entry.frame,alpha=alpha}
                s.frames[#s.frames+1]=item; s.byFrame[entry.frame]=item
                keepHidden(entry.frame,entry.name)
            end
        end
        if item and call(entry.frame,"GetAlpha")~=0 then
            item.forcing=true
            pcall(entry.frame.SetAlpha,entry.frame,0)
            item.forcing=false
            count=count+1
        end
    end
    return count
end

-- Confere no instante do print: tudo o que foi escondido está com alfa 0, nenhuma janela de chat ficou de fora e as
-- CVars conhecidas estão desligadas. Devolve ok e a lista do que está visível.
function P.Check(s)
    if type(s)~="table" then return false,{"sem sessão"} end
    local visible={}
    local hidden={}
    for _,entry in ipairs(s.frames) do
        hidden[entry.frame]=true
        local alpha=call(entry.frame,"GetAlpha")
        if alpha~=0 then visible[#visible+1]=entry.name end
    end
    for _,entry in ipairs(targets(s.options)) do
        if not hidden[entry.frame] and call(entry.frame,"IsVisible")==true and (call(entry.frame,"GetEffectiveAlpha") or 1)>0 then
            visible[#visible+1]=entry.name
        end
    end
    for _,name in ipairs(P.CVARS) do
        local value=readCVar(name)
        if value~=nil and value~=P.OFF then visible[#visible+1]=name.."="..value end
    end
    if s.own and call(s.own,"GetAlpha")~=0 then visible[#visible+1]=P.OWN end
    return #visible==0,visible
end

-- A pilha começa em TOOLTIP 100. O fundo opaco elimina todos os estratos inferiores.
-- Inspecione também filhos com estrato próprio e regiões que ultrapassam o pai.
function P.CheckScene(root,cover)
    local function box(object,owner)
        local ok,x,y,w,h=pcall(object.GetRect,object)
        if not ok or not plain(x) or not plain(y) or not plain(w) or not plain(h) then return end
        local k=call(owner,"GetEffectiveScale") or 1
        return {left=x*k,bottom=y*k,width=w*k,height=h*k}
    end
    local crop=box(root,root)
    local level=call(cover,"GetFrameLevel")
    if not crop or crop.width<=0 or crop.height<=0 or call(root,"IsVisible")~=true then return false,"pilha sem recorte" end
    if not level or call(cover,"GetFrameStrata")~="TOOLTIP" or call(cover,"IsVisible")~=true
        or call(cover,"GetEffectiveAlpha")~=1 or call(root,"GetFrameStrata")~="TOOLTIP"
        or (call(root,"GetFrameLevel") or 0)<=level then return false,"fundo ou pilha fora de posição" end
    local fill=cover.fill
    local area=fill and box(fill,cover)
    if not area or call(fill,"IsVisible")~=true or call(fill,"GetAlpha")~=1
        or area.left>crop.left or area.bottom>crop.bottom
        or area.left+area.width<crop.left+crop.width or area.bottom+area.height<crop.bottom+crop.height then
        return false,"fundo não cobre o recorte"
    end
    local enumerate=G("EnumerateFrames")
    local function visit(frame)
        if frame==root or frame==cover or call(frame,"IsForbidden")==true or call(frame,"IsVisible")~=true then return end
        local strata=call(frame,"GetFrameStrata")
        if (strata=="TOOLTIP" and (call(frame,"GetFrameLevel") or 0)>=level or strata=="CURSOR")
            and (call(frame,"GetEffectiveAlpha") or 1)>0 then
            if enumerate then
                local parent=call(frame,"GetParent")
                while parent do
                    if parent==root then return end
                    parent=call(parent,"GetParent")
                end
            end
            local kind=call(frame,"GetObjectType")
            if (kind=="PlayerModel" or kind=="ModelScene" or kind=="Cooldown" or kind=="EditBox")
                and addon.LayoutCheck.Intersect(crop,box(frame,frame)) then return call(frame,"GetName") or kind end
            for _,region in ipairs({frame:GetRegions()}) do
                if call(region,"IsVisible")==true and (call(region,"GetAlpha") or 1)>0
                    and addon.LayoutCheck.Intersect(crop,box(region,frame)) then
                    return call(frame,"GetName") or "região externa"
                end
            end
        end
        if enumerate then return end
        for _,child in ipairs({frame:GetChildren()}) do
            local hit=visit(child)
            if hit then return hit end
        end
    end
    -- Inclui quadros sem pai ou fora da árvore de UIParent.
    if enumerate then
        local frame=enumerate()
        while frame do
            local hit=visit(frame)
            if hit then return false,hit end
            frame=enumerate(frame)
        end
        return true
    end
    local hit=visit(UIParent)
    return not hit,hit
end

-- Devolve tudo como estava e confere. A CVar devolvida sai da guarda; a recusada fica guardada para o login seguinte
-- (ou o fim do combate). Devolve ok e a lista do que não voltou.
function P.Restore(s,store)
    if type(s)~="table" or s.restored then return true,{} end
    s.restored=true
    if active==s then active=nil end
    local wrong={}
    if s.own then
        addon.NotificationsUI.SetShotHidden(false)
        if call(s.own,"GetAlpha")==0 then wrong[#wrong+1]=P.OWN end
    end
    for _,entry in ipairs(s.frames) do
        -- O último alfa que o chat pediu durante o print (aba acesa por mensagem nova) ou o de antes.
        local target=entry.wanted or entry.alpha
        pcall(entry.frame.SetAlpha,entry.frame,target)
        local alpha=call(entry.frame,"GetAlpha")
        if type(alpha)~="number" or math.abs(alpha-target)>P.ALPHA_STEP then wrong[#wrong+1]=entry.name end
    end
    for _,entry in ipairs(s.cvars) do
        if not combat() and writeCVar(entry.name,entry.value) then
            if store and store.ReleaseShotCVar then store.ReleaseShotCVar(entry.name) end
        else
            wrong[#wrong+1]=entry.name
        end
    end
    return #wrong==0,wrong
end

-- Login seguinte a uma queda (ou fim do combate): devolve as CVars que ficaram guardadas. Fora de combate.
function P.Recover(store)
    if not store or not store.HeldShotCVars or combat() then return 0,0 end
    local held=store.HeldShotCVars()
    local restored,failed=0,0
    for name,value in pairs(held or {}) do
        if writeCVar(name,value) then store.ReleaseShotCVar(name); restored=restored+1
        else failed=failed+1 end
    end
    return restored,failed
end
