local addonName, addon = ...
local Wow, Text = addon.Wow, addon.Text
local journal, blockedCode, currentCharacterKey
local diagnostics, diagnosticCode, currentGameEvent
local settings, minimap
local profiles, profileBound
local selfTest, selfTestCode
local pendingEvents = 0
local inWorld = false
local initialized = false
local interfaceInWorld = false
local artConfirmed = false
local cinema,questReceipt,effects
local warnings = {}
local questDialogs = addon.QuestSession.New()
addon.QuestDialogs = questDialogs
local gossipDialogs = addon.GossipSession.New()
addon.GossipDialogs = gossipDialogs
local merchantDialogs = addon.MerchantSession.New()
addon.MerchantDialogs = merchantDialogs

local function reason(code)
    return Text.errors[code] or code
end

local function warn(code)
    if code == "duplicate_location" or code == "duplicate_quest" or code == "duplicate_gossip" or code == "uncorrelated_gossip" or warnings[code] then
        return
    end
    warnings[code] = true
    Wow.Print(string.format(Text.captureFailed, reason(code)))
end

local function questIssue(code)
    if code and not warnings["quest_" .. code] then
        warnings["quest_" .. code] = true
        Wow.Print(string.format(Text.questPartial, reason(code)))
    end
end
local captureTypes={ GOSSIP_SHOW="GOSSIP_VIEWED", GOSSIP_OPTIONS_REFRESHED="GOSSIP_VIEWED", QUEST_GREETING="GOSSIP_VIEWED",
    QUEST_DETAIL="QUEST_OFFERED", QUEST_PROGRESS="QUEST_PROGRESS_VIEWED", QUEST_ACCEPTED="QUEST_ACCEPTED",
    QUEST_TURNED_IN="QUEST_COMPLETED", QUEST_OFFER_UNIDENTIFIED="QUEST_OFFER_UNIDENTIFIED" }
local function rejected(code,kind,field,detail,payload,stage)
    if code=="duplicate_location" or code=="duplicate_quest" or code=="duplicate_gossip" then return end
    detail=detail or addon.DiagnosticAPI.Capture(code)
    addon.DiagnosticAPI.Record("capture",code,detail,{gameEvent=currentGameEvent,
        captureType=kind or captureTypes[currentGameEvent],field=field,stage=stage or "append"},payload)
    pcall(addon.SentinelAPI.Rejected,kind or captureTypes[currentGameEvent],code)
end
local function captureWarning(code,context)
    context=context or {}
    rejected(code,context.captureType,context.field,context.detail,context.model,"capture_read")
    warn(code)
end

local function append(kind, key, payload)
    -- O autoteste nunca grava no diário; qualquer tentativa durante seus passos é recusada e contada.
    if addon.SelfTestAPI.InStep() then addon.SelfTestAPI.BlockedWrite(); return end
    local timestamp, code, field, detail = Wow.ServerTime()
    if timestamp == nil then
        rejected(code,kind,field,detail,payload,"timestamp")
        warn(code)
        return
    end
    local ok, id, failure, path = addon.DiagnosticAPI.Try(journal.Append,kind,key,timestamp,payload)
    if not ok then
        rejected("capture_error",kind,nil,id,payload)
        warn("capture_error")
        return
    end
    if not id then
        rejected(failure,kind,path,nil,payload)
        warn(failure)
    else
        pendingEvents = math.min(pendingEvents + 1, addon.Schema.MAX_EVENTS)
        pcall(addon.SentinelAPI.Appended,kind)
        if minimap then minimap.RefreshTooltip() end
        addon.ConfigurationUI.RefreshInfo()
    end
    return id,failure
end

local function captureContext()
    local payload, code, field, detail = Wow.ReadCharacter()
    if not payload then
        rejected(code,"CHARACTER_CONTEXT",field,detail,nil,"character_read")
        warn(code)
        return
    end
    if append("CHARACTER_CONTEXT", payload.guid, payload) then
        currentCharacterKey = payload.guid
    end
end

local function captureLocation()
    if not currentCharacterKey then
        captureContext()
    end
    if not currentCharacterKey then
        return
    end
    local payload, code, field, detail = Wow.ReadLocation()
    if not payload then
        -- A zona ainda não existe durante algumas transições; a próxima
        -- notificação de local repete a leitura sem inventar uma localização.
        if code=="api_unavailable" and field=="payload.zone" then return end
        rejected(code,"LOCATION_CHANGED",field,detail,nil,"location_read")
        warn(code)
        return
    end
    append("LOCATION_CHANGED", currentCharacterKey, payload)
end

local function appendDialogue(kind, model)
    if not journal or not inWorld then return end
    if not currentCharacterKey then captureContext() end
    if currentCharacterKey then
        local id,code=append(kind,currentCharacterKey,model)
        if model.quest and model.quest.id and (id or code=="duplicate_quest") then
            questReceipt={questID=model.quest.id,kind=kind}
            if cinema then cinema.Recorded(kind,model.quest.id) end
        end
        return id
    end
end

-- Comércio: transação confirmada por evidência; sem deduplicação.
local function appendMerchant(kind, payload)
    if not journal or not inWorld then return end
    if not currentCharacterKey then captureContext() end
    if currentCharacterKey then return append(kind, currentCharacterKey, payload) end
end

local captures = {
    addon.QuestCapture.New({ Session = questDialogs, API = addon.QuestAPI,
        Append = appendDialogue, Warn = captureWarning, Issue = questIssue,
        -- Nova leitura curta da oferta sem ID: fora do handler do evento, com falha contida.
        Defer = function(callback, delay)
            return addon.ConversationPlatform.Defer(function()
                currentGameEvent = "QUEST_DETAIL"
                local ok, fault = addon.DiagnosticAPI.Try(callback)
                if not ok then rejected("capture_error", "QUEST_OFFERED", nil, fault, nil, "capture_retry") end
            end, delay)
        end,
        -- Oferta degradada é esperada: diagnóstico único da captura, sem aviso de falha no chat.
        Notice = function(code, context)
            rejected(code, context.captureType, context.field,
                context.detail and addon.DiagnosticAPI.Capture(context.detail) or nil, nil, "capture_read")
        end,
        Updated = function() if cinema then cinema.Handle("QUEST_DETAIL") end end }),
    addon.GossipCapture.New({ Session = gossipDialogs, API = addon.GossipAPI,
        Append = appendDialogue, Warn = captureWarning,
        Issue = function(code)
            if code and not warnings["gossip_" .. code] then
                warnings["gossip_" .. code] = true
                Wow.Print(string.format(Text.gossipPartial, reason(code)))
            end
        end,
        FindConversation = function(model)
            if journal and inWorld and currentCharacterKey then
                return journal.FindConversation(currentCharacterKey, model)
            end
        end }),
    addon.MerchantCapture.New({ Session = merchantDialogs, API = addon.MerchantAPI, Append = appendMerchant,
        Try = addon.DiagnosticAPI.Try,
        -- Leitura coalescida fora do handler do evento, com falha contida.
        Defer = function(callback, delay)
            return addon.ConversationPlatform.Defer(function()
                local ok, fault = addon.DiagnosticAPI.Try(callback)
                if not ok then rejected("capture_error", "MERCHANT_VIEW", nil, fault, nil, "merchant_read") end
            end, delay)
        end,
        Notice = function(code, context)
            rejected(code, context.captureType, context.field,
                context.detail and addon.DiagnosticAPI.Capture(context.detail) or nil, nil, "merchant_capture")
        end,
        Updated = function() if cinema then cinema.Handle("NERDWOW_MERCHANT_REFRESH") end end,
        Recorded = function(kind, payload) if cinema then cinema.Recorded(kind, payload) end end }),
}
local dialogueEvents = {}
for _, module in ipairs({ addon.QuestCapture, addon.GossipCapture, addon.MerchantCapture }) do
    for _, event in ipairs(module.Events) do dialogueEvents[#dialogueEvents + 1] = event end
end
dialogueEvents[#dialogueEvents + 1] = "PLAYER_REGEN_DISABLED"
dialogueEvents[#dialogueEvents + 1] = "QUEST_LOG_UPDATE"
dialogueEvents[#dialogueEvents + 1] = "PLAYER_REGEN_ENABLED"
dialogueEvents[#dialogueEvents + 1] = "PLAYER_SPECIALIZATION_CHANGED"
dialogueEvents[#dialogueEvents + 1] = "PLAYER_TALENT_UPDATE"
-- Prints do autoteste: o resultado do Screenshot() chega por evento (SelfTestAPI.Handle).
dialogueEvents[#dialogueEvents + 1] = "SCREENSHOT_SUCCEEDED"
dialogueEvents[#dialogueEvents + 1] = "SCREENSHOT_FAILED"
for _,event in ipairs(addon.CinematicIntegration.Events) do dialogueEvents[#dialogueEvents+1]=event end
-- Sentinela passivo: ações bloqueadas do NerdWow e atualização das bolsas (esta já vem do comércio).
for _,event in ipairs(addon.SentinelAPI.EVENTS) do
    local known=false
    for _,name in ipairs(dialogueEvents) do if name==event then known=true end end
    if not known then dialogueEvents[#dialogueEvents+1]=event end
end
cinema = addon.ConversationController.New({ GetModel = function()
        return merchantDialogs.GetCurrent() or questDialogs.GetCurrent() or gossipDialogs.GetCurrent()
    end,
    Prepare=function(model)
        if model.kind == "merchant" then
            -- Janela de comércio desligada: a Blizzard conduz o vendedor, sem falha.
            if not (settings and settings.Get().merchantEnabled) then return nil, "merchant_native_quiet" end
            local view, code = addon.MerchantPresentation.Build(model)
            -- 0.53.0: o pergaminho abre ao lado da bolsa visível: a aba Bolsas do NerdWow (substituição ligada) ou as
            -- bolsas da Blizzard (desligada). A coluna de bolsa dentro do pergaminho saiu com a bolsa de pergaminho.
            if view then
                view.bagPreferences = settings.Get()
                view.nativeBags = true
            end
            return view, code
        end
        -- ID obtido por fonte alternativa sem a missão exposta ao QuestFrame: a Blizzard conduz, sem falha.
        if model.quest and not addon.QuestPlatform.IsCurrent(model) then return nil,"quest_native_quiet" end
        if model.quest then
            local view,code=addon.QuestPresentation.Build(model,addon.QuestPlatform.ReadState(model),questReceipt)
            addon.DiagnosticAPI.Try(addon.SentinelAPI.QuestShown,model,view,code)
            return view,code
        end
        return addon.Conversation.Build(model)
    end,
    IsEnabled = function() return interfaceInWorld and settings and settings.Get().dialogEnabled end,
    -- Preferências da conversa com a camada de peças do perfil em uso (lugar, escala e opacidade).
    GetPreferences=function()
        local preferences=settings and settings.Get() or {}
        preferences.pieces=profiles and profiles.Pieces() or {}
        return preferences
    end,
    Platform = addon.ConversationPlatform, View = addon.ConversationView,
    Effects={Enter=function(model) if effects then effects.Enter(model) end end,
        Leave=function(immediate) if effects then effects.Leave(immediate) end end,
        Suspend=function() if effects then effects.Suspend() end end},
    Try = addon.DiagnosticAPI.Try,
    Diagnose = function(fault,context,model)
        addon.DiagnosticAPI.Record("interface",addon.DiagnosticAPI.Code(fault),fault,context,model)
    end,
    Report = function(fault) Wow.Print(string.format(Text.cinemaFailure,reason(addon.DiagnosticAPI.Code(fault)))) end })

local function tooltip()
    local view = { version = Wow.Version() }
    if journal then
        local status = journal.GetStatus()
        view.totalEvents = status.totalEvents
        view.pendingEvents = math.min(pendingEvents, status.totalEvents)
        view.lastTime = status.lastTimestamp and Wow.FormatTime(status.lastTimestamp) or Text.noTime
    else
        view.blockedReason = reason(blockedCode or "not_initialized")
    end
    return addon.MinimapButton.Tooltip(view, Text)
end

Wow.RegisterCommand(function(message)
    local argument = (message or ""):match("^%s*(.-)%s*$"):lower()
    if argument == "sincronizar" then
        Wow.RequestSync()
        return
    end
    if argument=="config" then addon.ConfigurationUI.Open(); return end
    if argument=="missoes" then addon.QuestWindow.Toggle(); return end
    if argument=="colecoes" then addon.CollectionsUI.Toggle(); return end
    if argument=="economia" or argument=="eco" then addon.EconomyUI.Toggle(); return end
    if argument=="barras nativas" then
        if not settings then Wow.Print("Aguarde o carregamento das configurações."); return end
        settings.Set("actionBarsEnabled",false)
        if not InCombatLockdown() then
            Wow.Print(addon.NativeActions.Active() and "Não foi possível devolver as barras. Use /reload."
                or "Barras de ação do jogo selecionadas.")
        end
        return
    end
    if argument=="desempenho" then addon.Performance.Command(Wow.Print); return end
    if argument=="editar" then addon.EditMode.Open(); return end
    if argument=="mouse" then
        local ok,fault=addon.DiagnosticAPI.Try(addon.ReplacedFrames.Print,Wow.Print)
        if not ok then
            addon.DiagnosticAPI.Record("interface","mouse_audit_failed",fault,{stage="mouse_command"})
            Wow.Print("Falha na inspeção do mouse. Consulte /nerdwow diagnostico.")
        end
        return
    end
    if argument == "fontes" then
        if not initialized then Wow.Print(Text.fontsNotReady); return end
        local ok,fault=addon.DiagnosticAPI.Try(addon.FontAPI.Test,Wow.Print)
        if not ok then
            addon.DiagnosticAPI.Record("interface","font_test_failed",fault,{gameEvent="COMMAND_FONTES",stage="font_probe"})
            Wow.Print(Text.fontsFailed)
        end
        if not diagnostics then Wow.Print(string.format(Text.diagnosticsBlocked,reason(diagnosticCode))) end
        return
    end
    if addon.Performance.Busy() and argument:find("^autoteste") then Wow.Print("Aguarde o fim da medição de CPU."); return end
    if argument == "autoteste" or argument == "autoteste limpar" or argument == "autoteste bancos" then
        if not initialized or not settings then Wow.Print(string.format(Text.selfTestRefused,Text.selfTestReasons.self_test_world)); return end
        if not selfTest then
            local message=Text.selfTestOpenReasons[selfTestCode] or Text.selfTestOpenReasons.not_initialized
            Wow.Print(string.format(Text.selfTestBlocked,message))
            return
        end
        if argument == "autoteste limpar" then
            local blocked = addon.SelfTestAPI.Running() and "self_test_running"
                or addon.SelfTestAPI.ReloadPending() and "self_test_reload"
            if blocked then Wow.Print(string.format(Text.selfTestRefused,Text.selfTestReasons[blocked])); return end
            Wow.Print(string.format(Text.selfTestCleared,selfTest.Clear()))
            return
        end
        if not interfaceInWorld then
            if argument=="autoteste bancos" then addon.SelfTestAPI.BankRefused(selfTest,"self_test_world") end
            Wow.Print(string.format(Text.selfTestRefused,Text.selfTestReasons.self_test_world)); return
        end
        Wow.Print("ANÁLISE DE IMPACTO DA ENTREGA | "..argument.." · ação do usuário. Sessão do Retail ocupada, interface e capturas até o fim. Duração variável, sem controle externo de teclado ou mouse.")
        local started,code=addon.SelfTestAPI.Start({Settings=settings,Store=selfTest,Profiles=profiles,Banks=argument=="autoteste bancos",
            MinimapSurface=function() return minimap and minimap.Surface() end,
            Effects={Enter=function(model) if effects then effects.Enter(model) end end,
                ShieldParts=function() return effects and effects.ShieldParts() or {} end,
                RecoveryPending=function() return effects~=nil and effects.RecoveryPending() end,
                Leave=function(immediate) if effects then effects.Leave(immediate) end end,
                Suspend=function() if effects then effects.Suspend() end end},
            Busy=function()
                local surface=addon.ConversationView.Surface()
                return merchantDialogs.GetCurrent()~=nil or questDialogs.GetCurrent()~=nil or gossipDialogs.GetCurrent()~=nil
                    or (surface~=nil and surface.shown)
            end,
            Report=function(status,summary)
                local counts=summary.counts
                Wow.Print(string.format(Text.selfTestDone,Text.selfTestStatus[status] or status,counts.checks,counts.passed,counts.failed,counts.skipped))
                if summary.reason then Wow.Print(Text.selfTestReasons[summary.reason] or summary.reason) end
                if summary.themes and #summary.themes>0 then
                    local names={}
                    for _,key in ipairs(summary.themes) do names[#names+1]=addon.DialogueThemes.NAMES[key] or key end
                    Wow.Print(string.format(Text.selfTestThemes,#names,table.concat(names,", ")))
                end
                for index=1,math.min(3,#summary.failures) do
                    local failure=summary.failures[index]
                    local scene=(failure.scene or "?")..(failure.theme and " ("..(addon.DialogueThemes.NAMES[failure.theme] or failure.theme)..")" or "")
                    Wow.Print(string.format(Text.selfTestFailure,scene,tostring(failure.textSize or "—"),
                        failure.check or "?",addon.DiagnosticAPI.ChatText(failure.region or failure.detail or "")))
                end
                Wow.Print(Text.selfTestNext)
            end})
        if started then Wow.Print(Text.selfTestStarted)
        else Wow.Print(string.format(Text.selfTestRefused,Text.selfTestReasons[code] or code)) end
        return
    end
    if argument=="sonda conjuracao ligar" or argument=="sonda conjuracao desligar" or argument=="sonda conjuracao" then
        local want=argument=="sonda conjuracao ligar"
        if argument=="sonda conjuracao" then Wow.Print(Text.castProbeUsage)
        elseif addon.CastDurationProbe.SetEnabled(want) then Wow.Print(want and Text.castProbeOn or Text.castProbeOff)
        else Wow.Print(Text.castProbeUnavailable) end
        return
    end
    if argument == "diagnostico" then
        addon.CastDurationProbe.Report(Wow.Print,Text)
        if not diagnostics then Wow.Print(string.format(Text.diagnosticsBlocked,reason(diagnosticCode or "not_initialized"))); return end
        local bytes,within=addon.database.Size()
        if bytes>addon.Schema.BUDGET.Warning then
            Wow.Print(string.format("%s · dados salvos estimados em %.2f MiB. Orçamento total de 5 MiB.",
                within and "Aviso" or "Limite excedido",bytes/1048576))
        end
        local recent=diagnostics.Recent(5)
        Wow.Print(string.format(Text.diagnosticsHeader,diagnostics.GetStatus().total))
        if #recent==0 then Wow.Print(Text.diagnosticsEmpty) end
        for _, entry in ipairs(recent) do
            local context=entry.context
            local function value(v) return addon.DiagnosticAPI.ChatText(v or Text.unavailable) end
            local description=addon.DiagnosticAPI.ChatText(entry.message or Text.diagnosticsRedacted)
            Wow.Print(string.format(Text.diagnosticsLine,entry.lastTimestamp and Wow.FormatTime(entry.lastTimestamp) or Text.noTime,
                value(entry.code),entry.count,value(context.gameEvent),value(context.captureType or context.moment),
                value(context.field or context.stage),context.creatureID and tostring(context.creatureID) or "?",
                value(entry.version),description))
        end
        return
    end
    -- 0.56.4: diagnóstico dos itens novos (Processos/Comandos ingame.md).
    if argument == "novos" then
        local report = addon.NewItemsAPI and addon.NewItemsAPI.Report()
        if not report then Wow.Print(Text.newItemsUnavailable); return end
        Wow.Print(string.format(Text.newItemsHeader, report.enabled and Text.newItemsOn or Text.newItemsOff,
            report.open and Text.newItemsOpen or Text.newItemsClosed, report.remembered, report.bytes))
        if not report.stored then Wow.Print(Text.newItemsNoStore) end
        -- 0.57.1: além da regra, o que os botões mostram de fato, região por região, e a linha do tempo da entrada.
        for _, row in ipairs(report.bags) do
            Wow.Print(string.format(Text.newItemsLine, row.name, row.game, row.seen, row.wait, row.glow))
            local r = row.regions
            Wow.Print(string.format(Text.newItemsRegions, row.lit, row.unauthorized, r.NewItemTexture or 0, r.flash or 0,
                r.flashAnim or 0, r.newitemglowAnim or 0, r.BattlepayItemTexture or 0, r.BagIndicator or 0, r.ExtendedSlot or 0))
            if #row.list > 0 then Wow.Print(string.format(Text.newItemsUnauthorized, table.concat(row.list, "; "))) end
        end
        local line = report.timeline
        if not line or #line.stages == 0 then Wow.Print(Text.newItemsTimelineEmpty); return end
        Wow.Print(string.format(Text.newItemsTimelineHeader, Text.newItemsKinds[line.kind] or line.kind))
        for _, s in ipairs(line.stages) do
            Wow.Print(string.format(Text.newItemsTimelineLine, Text.newItemsStages[s.s] or s.s, s.t / 1000, s.game, s.items,
                s.guid, s.wait, s.lit, s.unauth))
        end
        return
    end
    if argument == "botao" then
        if not settings then
            Wow.Print(Text.buttonNotReady)
            return
        end
        local hidden = settings.Toggle("minimapHidden")
        Wow.Print(hidden and Text.buttonHidden or Text.buttonShown)
        return
    end
    if argument == "dialogo" then
        if not settings then Wow.Print(Text.dialogNotReady); return end
        local enabled = settings.Toggle("dialogEnabled")
        Wow.Print(enabled and Text.dialogEnabled or Text.dialogDisabled)
        return
    end
    if argument ~= "ajuda" and argument ~= "?" then
        if journal then
            local status = journal.GetStatus()
            local kind = status.lastType
            Wow.Print(string.format(Text.status, Wow.Version(), status.schemaVersion,
                status.totalEvents, Text.eventTypes[kind] or kind or Text.noEvent,
                status.lastTimestamp and Wow.FormatTime(status.lastTimestamp) or Text.noTime))
        else
            Wow.Print(string.format(Text.blocked, reason(blockedCode or "not_initialized")))
        end
    end
    Wow.Print(Text.help)
end)

local function announceCornerButtons()
    if not profileBound or not profiles then return end
    profiles.AnnounceCorners(function(title)
        local message=string.format(Text.cornerNewButton,title)
        local status=addon.NotificationsUI.Notify({type="system",title=message})
        if not status or status=="off" then Wow.Print(message) end
        return true
    end)
end

-- Perfil do personagem: na primeira entrada no mundo, o personagem usa o perfil dele ou o Padrão da conta.
local function bindProfile()
    if not profiles or profileBound or InCombatLockdown() then return end
    local payload=Wow.ReadCharacter()
    if type(payload)~="table" or type(payload.guid)~="string" or type(payload.name)~="string" then return end
    local label=payload.name
    if type(payload.realm)=="string" and payload.realm~="" and #(label.." · "..payload.realm)<=addon.Profiles.NAME_MAX then
        label=label.." · "..payload.realm
    end
    local ok,fault=addon.DiagnosticAPI.Try(profiles.Bind,payload.guid,label)
    if ok then profileBound=true; announceCornerButtons()
    else addon.DiagnosticAPI.Record("interface","profile_bind_failed",fault,{stage="profile_bind"}) end
end

-- Registro de taint: restaura o valor guardado pelo autoteste na sessão seguinte e aplica a opção do livro.
local function taintLogSession()
    if not selfTest or not settings then return end
    local ok,fault=addon.DiagnosticAPI.Try(addon.SelfTestAPI.TaintLogSession,selfTest,settings)
    if not ok then addon.DiagnosticAPI.Record("interface","taint_log_failed",fault,{stage="taint_log"}) end
    -- 0.24.2: CVars desligadas num print do autoteste que o jogo fechou antes de devolver.
    ok,fault=addon.DiagnosticAPI.Try(addon.SelfTestAPI.PrivacySession,selfTest)
    if not ok then addon.DiagnosticAPI.Record("interface","shot_privacy_failed",fault,{stage="shot_privacy"}) end
    -- 0.59.2: escala da interface do jogador que o autoteste não conseguiu devolver (queda ou fim em combate).
    ok,fault=addon.DiagnosticAPI.Try(addon.SelfTestAPI.ScaleSession,selfTest,settings)
    if not ok then addon.DiagnosticAPI.Record("interface","self_test_scale_failed",fault,{stage="self_test_scale"}) end
end

Wow.Listen(function(event, loadedName, experience, money)
    currentGameEvent=event
    if event == "ADDON_LOADED" then
        if initialized and effects then effects.Handle(event,loadedName) end
        if loadedName ~= addonName or initialized then
            return
        end
        initialized = true
        local diagnosticRoot
        diagnostics,diagnosticRoot,diagnosticCode=addon.Diagnostics.Open(addon.database.ReadDiagnostics())
        if diagnostics then
            addon.database.BindDiagnostics(diagnosticRoot)
            addon.DiagnosticAPI.Bind(function(entry)
                local stored=diagnostics.Append(entry)
                pcall(addon.SentinelAPI.Fault,entry)
                return stored
            end)
        end
        local selfTestRoot, trimmedRuns
        selfTest,selfTestRoot,selfTestCode,trimmedRuns=addon.SelfTest.Open(addon.database.ReadSelfTest())
        if selfTest then
            addon.database.BindSelfTest(selfTestRoot)
            -- 0.57.1: linha do tempo dos itens novos na entrada no mundo, para o leitor do autoteste.
            addon.NewItemsAPI.UseTimelineStore(selfTest.SetNewItemsTimeline)
            if trimmedRuns>0 then
                addon.DiagnosticAPI.Record("interface","self_test_runs_trimmed",
                    {message=string.format(Text.selfTestRunsTrimmed,trimmedRuns)},{stage="self_test_open"})
            end
        end
        local fontsOK,fontsFault=addon.DiagnosticAPI.Try(function()
            addon.FontAPI.Preload()
            local viewport=addon.DiagnosticAPI.Dimensions(UIParent)
            addon.QuestView.Preload(viewport.viewportWidth,viewport.viewportHeight)
        end)
        if not fontsOK then
            addon.DiagnosticAPI.Record("interface","font_preload_failed",fontsFault,{stage="font_preload"})
        end
        local settingsRoot, repaired
        settings, settingsRoot, repaired = addon.Settings.Open(addon.database.ReadSettings())
        addon.database.BindSettings(settingsRoot)
        local organizerOK,organizerSettings,organizerCode,conflicts=addon.DiagnosticAPI.Try(addon.OrganizerSettings.Open,settingsRoot,settings)
        if not organizerOK then
            addon.DiagnosticAPI.Record("interface","organizer_scope_failed",organizerSettings,{stage="organizer_migration"})
            organizerSettings=nil
        elseif organizerCode then
            addon.DiagnosticAPI.Record("interface","organizer_scope_failed",{message=organizerCode},{stage="organizer_migration"})
        elseif conflicts and conflicts>0 then
            addon.DiagnosticAPI.Record("interface","organizer_scope_merged",
                {message=string.format("Conflitos de regras de abas e modos resolvidos: %d.",conflicts)},{stage="organizer_migration"})
        end
        -- Perfis de interface: migração aditiva das configurações atuais para o perfil Padrão.
        local profilesOK,opened=addon.DiagnosticAPI.Try(addon.Profiles.Open,settingsRoot,settings,{
            Locked=InCombatLockdown,
            Notify=function(name) Wow.Print("Perfil “"..name.."” carregado pela especialização.") end,
        })
        if profilesOK then profiles=opened; addon.Window.profiles=opened
        else addon.DiagnosticAPI.Record("interface","profiles_open_failed",opened,{stage="profiles_open"}) end
        addon.EditMode.Initialize({Settings=settings,Profiles=profiles})
        addon.SentinelAPI.Initialize({Store=function() return selfTest and selfTest.Sentinel() end,
            Enabled=function() return settings.Read("sentinelEnabled")~=false end,
            Version=Wow.Version, Effects=function() return effects end,
            Dialog=function()
                if merchantDialogs.GetCurrent() then return "vendedor" end
                if questDialogs.GetCurrent() then return "missao" end
                if gossipDialogs.GetCurrent() then return "conversa" end
            end})
        -- A recuperação da câmera (uma tentativa por carga) espera o PLAYER_ENTERING_WORLD seguinte, com o
        -- personagem e a câmera do mundo prontos (effects.Handle).
        effects=addon.CinematicIntegration.New({Preferences=settings.Get})
        local artOK,artFault=addon.DiagnosticAPI.Try(addon.ThemeArt.Verify)
        if not artOK then addon.DiagnosticAPI.Record("interface","theme_crest_check_failed",artFault,{stage="theme_crest"}) end
        for _, field in ipairs(repaired) do
            Wow.Print(string.format(Text.settingsRecovered, Text.settingsFields[field] or field))
        end
        local saved = addon.database.Read()
        local root
        local droppedBefore = type(saved) == "table" and saved.droppedEvents or 0
        journal, root, blockedCode = addon.Journal.Open(saved)
        if journal then
            addon.database.Bind(root)
            local status = journal.GetStatus()
            if status.droppedEvents > droppedBefore then
                Wow.Print(string.format(Text.retention, status.droppedEvents, addon.Schema.MAX_EVENTS))
            end
        else
            rejected(blockedCode,nil,"journal",nil,nil,"open")
            Wow.Print(string.format(Text.blocked, reason(blockedCode)))
        end
        minimap = addon.MinimapUI.Create({ GetSettings = settings.Get,
            SetAngle=function(angle) return settings.Set("minimapAngle",angle) end,
            GetTooltip = tooltip, OnClick = Wow.RequestSync, OnRightClick=addon.ConfigurationUI.Open })
        addon.BagWindow.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
        -- 0.23.0: cantos inferiores, menu do jogo e janela Sobre (Integration/Corners.lua).
        addon.ChatUI.Initialize(settings, profiles)
        addon.CornersUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
        addon.StatusBarsUI.Initialize(settings)
        addon.ActionBarsUI.Initialize(settings)
        if profiles then addon.UnitFrame.WaitForProfile() end
        addon.PlayerFrameUI.Initialize(settings)
        addon.TargetFrameUI.Initialize(settings)
        addon.CenterFade.Initialize(settings)
        -- 0.26.0: minimapa redesenhado (Integration/MinimapFrame.lua); o botão do NerdWow entra no aro dele.
        addon.MinimapFrameUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end,Button=minimap})
        -- 0.27.0: inventário da conta (Inventory/Account.lua, Integration/AccountInventory.lua) e a janela Itens da conta.
        local inventoryOK,inventoryFault=addon.DiagnosticAPI.Try(function()
            local inventory,inventoryRoot,inventoryCode=addon.AccountInventory.Open(addon.database.ReadInventory())
            if not inventory.ReadOnly() then addon.database.BindInventory(inventoryRoot) end
            if inventoryCode then addon.DiagnosticAPI.Record("interface","inventory_"..inventoryCode,{message=inventoryCode},{stage="inventory_open"}) end
            addon.AccountInventoryAPI.Initialize({Store=inventory,Settings=settings})
            addon.ProfessionsAPI.Initialize(inventory)
            addon.ProfessionWindow.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
            -- 0.28.0: organizar os bancos (Integration/BankOrganizer.lua); a tela é a aba Organizar da mesma janela.
            addon.BankOrganizerAPI.Initialize({Settings=settings,OrganizerSettings=organizerSettings})
            -- 0.53.0: janela Bolsas e profissões (Integration/BagsWindow.lua), que também é a bolsa do jogo.
            addon.BagsWindowUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
            -- 0.33.0: janela do organizador (Tela 9), peça própria.
            addon.BankOrganizerWindow.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
            addon.EconomyAPI.Initialize(inventory)
            addon.EconomyUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
            addon.MountAPI.Initialize(inventory)
            addon.Achievements.Initialize(inventory)
            addon.CollectionsUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
            addon.QuestRegister.Initialize(inventory)
            addon.QuestStories.Initialize(inventory)
            addon.QuestWindow.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
        end)
        if not inventoryOK then addon.DiagnosticAPI.Record("interface","inventory_failed",inventoryFault,{stage="inventory_open"}) end
        -- 0.24.0: notificações abaixo do minimapa (Integration/Notifications.lua).
        addon.NotificationsUI.Initialize(settings,{Pieces=function() return profiles and addon.Window.Effective(profiles.Pieces()) or {} end})
        settings.Subscribe(function(keys)
            local ok,fault=addon.DiagnosticAPI.Try(function()
                local changed={}; for _,key in ipairs(keys) do changed[key]=true end
                if changed.profile then announceCornerButtons() end
                if changed.minimapHidden then minimap.Refresh() end
                if changed.taintLogAlways then taintLogSession() end
                local merchantOpen = merchantDialogs.GetCurrent() ~= nil
                if changed.dialogEnabled or changed.merchantEnabled or merchantOpen and changed.bagEnabled then
                    cinema.Toggle()
                else
                    if changed.theme or changed.themeAuto or changed.speechSpeed or changed.numberHotkeys or changed.textSize
                        or changed.interfaceScale or changed.pieceAlpha or changed.pieces or changed.profile then cinema.Configure() end
                end
                addon.ConfigurationUI.Refresh()
                addon.EditMode.Refresh()
            end)
            if not ok then addon.DiagnosticAPI.Record("interface","configuration_apply_failed",fault,{stage="configuration_apply"}) end
        end)
        addon.ConfigurationUI.Initialize({Settings=settings,Profiles=profiles,
            Diagnostics=function() if diagnostics then return diagnostics.Recent(5) end; return nil,diagnosticCode or "not_initialized" end,
            ReadInfo=function(key)
                if key=="journal.limit" then return tostring(addon.Schema.MAX_EVENTS) end
                if not journal then return Text.unavailable end
                local status=journal.GetStatus()
                if key=="journal.total" then return status.totalEvents end
                if key=="journal.pending" then return math.min(pendingEvents,status.totalEvents) end
                if key=="journal.last" then
                    if not status.lastTimestamp then return Text.noTime end
                    return (Wow.FormatTime(status.lastTimestamp):match("(%d%d:%d%d:%d%d)") or Text.unavailable).." UTC"
                end
                return Text.unavailable
            end})
        return
    end
    if initialized then
        -- Combate, conversa real ou troca de mundo interrompem o autoteste antes de qualquer outro módulo.
        addon.SelfTestAPI.Handle(event,loadedName,experience)
        local sentinelOK,sentinelFault=addon.DiagnosticAPI.Try(addon.SentinelAPI.Handle,event,loadedName,experience)
        if not sentinelOK then addon.DiagnosticAPI.Record("interface","sentinel_failed",sentinelFault,{stage="sentinel"}) end
        if event=="SCREENSHOT_SUCCEEDED" or event=="SCREENSHOT_FAILED" then return end
        -- Eventos só do sentinela não seguem para as capturas (nem para a captura de lugar).
        if event=="ADDON_ACTION_BLOCKED" or event=="ADDON_ACTION_FORBIDDEN" then return end
        if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" then taintLogSession() end
        if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" then bindProfile() end
        if profileBound and (event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED"
            or event=="PLAYER_TALENT_UPDATE" or event=="PLAYER_SPECIALIZATION_CHANGED" and loadedName=="player") then
            local list,id,ready=Wow.ReadSpecializations()
            profiles.ObserveSpecs(list,id)
            if ready or not profiles.SpecState().enabled then addon.UnitFrame.ProfileReady() end
            if addon.ConfigurationUI.IsOpen() then addon.ConfigurationUI.Refresh() end
        end
        -- Brasões recusados no ADDON_LOADED têm uma segunda tentativa depois da tela de carregamento.
        if event=="PLAYER_ENTERING_WORLD" and not artConfirmed then
            artConfirmed=true
            local confirmOK,confirmFault=addon.DiagnosticAPI.Try(addon.ThemeArt.Confirm)
            if not confirmOK then addon.DiagnosticAPI.Record("interface","theme_crest_check_failed",confirmFault,{stage="theme_crest"}) end
        end
        -- Combate fecha o modo de edição salvando o que já foi feito.
        addon.EditMode.Handle(event)
        local effectEvent=effects and effects.Handle(event,loadedName)
        -- 0.55.0: estado lembrado das janelas abertas (Window.Keep) antes de sair do mundo.
        if event=="PLAYER_LEAVING_WORLD" then addon.Window.SaveOpen() end
        if event=="PLAYER_LEAVING_WORLD" then addon.ConfigurationUI.Close() else addon.ConfigurationUI.RefreshInfo() end
        -- Fim de combate só devolve atalhos/dica e restauração nativa pendente; nada reabre efeitos.
        if event=="PLAYER_REGEN_ENABLED" then cinema.Handle(event); return end
        if event=="QUEST_DETAIL" or event=="QUEST_PROGRESS" or event=="QUEST_COMPLETE" or event=="QUEST_ITEM_UPDATE"
            or event=="PLAYER_LEAVING_WORLD" then questReceipt=nil end
        if event == "PLAYER_ENTERING_WORLD" then interfaceInWorld = true
        elseif event == "PLAYER_LEAVING_WORLD" then interfaceInWorld = false end
        local handled = false
        for _, capture in ipairs(captures) do
            handled = capture.Handle(event, loadedName, experience, money) or handled
        end
        handled = cinema.Handle(event,loadedName) or handled
        if handled or effectEvent then return end
    end
    if not journal then
        return
    end
    if event == "PLAYER_LEAVING_WORLD" then
        inWorld, currentCharacterKey = false, nil
    elseif event == "PLAYER_ENTERING_WORLD" then
        inWorld, currentCharacterKey = true, nil
        captureContext()
        if currentCharacterKey then
            captureLocation()
        end
    elseif inWorld then
        captureLocation()
    end
end, dialogueEvents)
