local _,addon=...
local UI={}
addon.ConfigurationUI=UI
local services,book,view,deadline,canvas,sampleProfile
local flags,fontReport={},{}
-- Rascunho do código de layout e o último resultado do capítulo Perfis (só nesta sessão).
local profileState={code="",status=""}
local function fail(fault,stage)
    deadline=nil
    if view then pcall(view.Hide); view=nil end
    addon.DiagnosticAPI.Record("interface","configuration_error",fault,{stage=stage or "configuration"})
    addon.Wow.Print(addon.Text.configFailed)
end
local function safe(callback,stage)
    return function(...)
        local ok,value,code=addon.DiagnosticAPI.Try(callback,...)
        if not ok then fail(value,stage); return nil end
        return value,code
    end
end
function UI.Context()
    local r=addon.DialogueAPI.Reader()
    local map=r.Number(r.Call(C_Map.GetBestMapForUnit,"player"),1)
    local faction=r.String(r.Call(UnitFactionGroup,"player"))
    return {mapID=map},{faction=faction}
end
function UI.IsOpen() return view and view.IsOpen() or false end
function UI.Close()
    deadline=nil
    if view then
        if view.IsOpen() then addon.Window.Save("bookWindow") end
        view.Hide()
    end
end
function UI.Surface() return view and view.Surface() end
-- Inspeção do livro (autoteste e testes): peças, foco de teclado.
function UI.View() return view end
local specFixture
function UI.SetSampleProfileForTest(value) sampleProfile=value; UI.Refresh() end
function UI.SetSpecFixture(mode)
    specFixture=mode and {
        enabled=mode~="off",notice=true,bound=true,pending=mode=="pending" and "Grupo" or nil,
        links={[62]="Grupo",[63]="Solo"},current=62,
        specs={{id=62,name="Arcano",icon=135932},{id=63,name="Fogo",icon=135810},{id=64,name="Gélido",icon=135846}},
    } or nil
    UI.Refresh()
end
function UI.Refresh()
    if not UI.IsOpen() then return end
    if InCombatLockdown() then
        view.SuspendProtected()
        if services.Profiles then view.Pending(services.Profiles.SpecState().pending) end
        return
    end
    safe(function()
        local location,character=UI.Context()
        local theme=addon.DialogueThemes.Resolve(location,character,addon.DialogueThemes.Fixed({themeAuto=services.Settings.Read("themeAuto"),theme=services.Settings.Read("theme")}))
        flags.glass=theme.glass==true
        flags.targetFrameEnabled=services.Settings.Read("targetFrameEnabled")==true
        flags.actionBarsEnabled=services.Settings.Read("actionBarsEnabled")==true
        flags.petRowFloor=addon.ActionBarsUI~=nil and addon.ActionBarsUI.RowFloor~=nil and addon.ActionBarsUI.RowFloor()~=nil
        local snapshot=book.Snapshot()
        -- Depois de "Copiar meu layout", o campo do código recebe foco com o texto selecionado (Ctrl+C).
        snapshot.selectCode=UI.TakeExport()
        -- Rodapé (perfil em uso) e preferências de movimento da janela (Animações e Pó de fada).
        local state=specFixture or (services.Profiles and services.Profiles.SpecState())
        snapshot.profile=specFixture and "Solo" or sampleProfile or (services.Profiles and services.Profiles.Active())
        snapshot.pending=state and state.pending
        snapshot.motion=services.Settings.Read("reduceMotion")~=true
        snapshot.dust=services.Settings.Read("fairyDust")~=false
        local ready=view.Render(snapshot,theme)
        if ready then deadline=nil
        elseif not deadline then
            local ticket={}; deadline=ticket
            if not addon.ConversationPlatform.Defer(function()
                if deadline==ticket and UI.IsOpen() then
                    deadline=nil
                    safe(function()
                        addon.FontAPI.UseFallback("configuration_preparation_deadline")
                        UI.Refresh()
                    end,"configuration_prepare")()
                end
            end,2) then error("defer_unavailable") end
        end
    end,"configuration_layout")()
end
-- Capítulo pelo identificador (autoteste); o livro precisa estar aberto.
function UI.Select(id)
    if not UI.IsOpen() then return false end
    book.Select(id); UI.Refresh(); return true
end
-- Abre ou fecha o livro (0.25.0): item "Menu do Addon Nerdistórias" do menu do jogo e ação de atalho do Bindings.xml.
function UI.Toggle()
    if UI.IsOpen() then UI.Close(); return false end
    return UI.Open()
end
function UI.RefreshInfo()
    UI.Refresh()
end
function UI.Open()
    if InCombatLockdown() and not view then return false end
    if not services then addon.Wow.Print(addon.Text.configNotReady); return false end
    return safe(function()
        if not InCombatLockdown() then addon.FontAPI.Retry(); addon.Window.Recall("bookWindow") end
        if not view then
            view=addon.ConfigurationView.New({Settings=services.Settings,Select=function(id) addon.FontAPI.Retry(); book.Select(id); UI.Refresh() end,
                EditMode=function() return UI.EditMode() end,
                Move=function(delta) addon.FontAPI.Retry(); book.Move(delta); UI.Refresh() end,
                Write=function(id,value,chapter) return book.Write(id,value,chapter) end,
                Action=function(id,chapter) return book.Activate(id,chapter) end,
                Search=function(text) book.Search(text); UI.Refresh() end,
                Reset=function() return book.RequestReset() end,Close=UI.Close,
                Error=fail,Ready=UI.Refresh})
        end
        view.Open(); UI.Refresh(); return UI.IsOpen()
    end,"configuration_open")()==true
end
local function diagnosticText()
    local recent,code=services.Diagnostics()
    if not recent then return string.format(addon.Text.diagnosticsBlocked,addon.Text.errors[code] or code) end
    local lines={}
    for _,entry in ipairs(recent) do
        local context=entry.context or {}
        lines[#lines+1]=string.format("%s · %s (%dx) · v%s\n%s%s",
            entry.lastTimestamp and addon.Wow.FormatTime(entry.lastTimestamp) or addon.Text.noTime,
            addon.DiagnosticAPI.ChatText(entry.code),entry.count,entry.version or addon.Text.unavailable,
            addon.DiagnosticAPI.DisplayText(entry.message or addon.Text.diagnosticsRedacted),
            context.stage and "\n"..addon.DiagnosticAPI.ChatText(context.stage) or "")
    end
    return #lines>0 and table.concat(lines,"\n\n") or addon.Text.diagnosticsEmpty
end
-- Resultado de uma operação de perfil, mostrado no próprio capítulo.
local function status(ok,code,message)
    flags.profileStatus=true
    if ok then profileState.status=message or ""
    else profileState.status=addon.Text.profileErrors[code] or tostring(code) end
    return ok,code
end
-- 0.27.0: itens da conta (Configuration/InventoryOptions.lua). Lista dos personagens guardados e "Esquecer" pelo
-- contrato público de addon.AccountInventoryAPI; nada daqui lê NerdWow_Inventory direto.
local inventoryPick
local function seenText(at)
    if type(at)~="number" or at<=0 then return "sem foto" end
    local d=rawget(_G,"date")
    return d and ("visto em "..d("%d/%m %H:%M",at)) or "visto"
end
local function inventoryInfo(key)
    local inv=addon.AccountInventoryAPI
    if not inv then return nil end
    if key=="inventory.characters" then
        local values={}
        for _,c in ipairs(inv.Characters()) do
            values[#values+1]={value=c.guid,text=(c.name or "?").." · "..(c.realm or "?").." · "..seenText(c.updated)}
        end
        if #values==0 then values[1]={value="",text="Nenhum personagem guardado ainda"} end
        return values
    end
    if key=="inventory.pick" then
        if inventoryPick then return inventoryPick end
        local first=inv.Characters()[1]
        return first and first.guid or ""
    end
    if key=="inventory.forgettable" then return #inv.Characters()>0 end
    -- 0.29.0: a opção de nome e ícone nas abas fica indisponível depois de um bloqueio do jogo.
    if key=="inventory.tabLookAvailable" then local o=addon.BankOrganizerAPI; return not o or o.TabLookAvailable() end
    -- 0.34.0: o organizador no banco da guilda do personagem (Não mexer, Só depositar, Organizar tudo).
    local o=addon.BankOrganizerAPI
    if key=="inventory.guildScopes" then return {
        {value="shared",text="Iguais para todos os personagens da guilda"},
        {value="own",text="Regras próprias deste personagem"},
    } end
    if key=="inventory.guildScope" then return o and o.GuildOwn() and "own" or "shared" end
    if key=="inventory.guildCopyAvailable" then return o and o.CanCopyGuild() or false end
    if key=="inventory.guildModes" then
        local values={}
        for _,m in ipairs(addon.BankOrganizer.GUILD_MODES) do values[#values+1]={value=m.key,text=m.name} end
        return values
    end
    if key=="inventory.guildMode" then return o and o.GuildMode() or addon.BankOrganizer.GUILD_MODE_DEFAULT end
    if key=="inventory.hasGuild" then return o~=nil and o.GuildKey()~=nil end
end
local function inventoryAction(operation)
    local inv=addon.AccountInventoryAPI
    if operation=="qlog" then
        if addon.QuestWindow.Toggle(true) then UI.Close(); return true end
        return nil,"inventory_unavailable"
    end
    if operation=="mounts" then
        if addon.CollectionsUI.Toggle(true) then UI.Close(); return true end
        return nil,"inventory_unavailable"
    end
    if operation=="economy" then
        if addon.EconomyUI.Toggle(true) then UI.Close(); return true end
        return nil,"inventory_unavailable"
    end
    if operation=="guildCopy" then
        local o=addon.BankOrganizerAPI
        local ok=o and o.CopyGuild()
        UI.Refresh()
        return ok==true
    end
    if operation=="open" then
        if addon.AccountItemsUI and addon.AccountItemsUI.Toggle then UI.Close(); addon.AccountItemsUI.Toggle(true); return true end
        return nil,"inventory_unavailable"
    end
    -- 0.28.0: aba Organizar da janela Itens da conta.
    if operation=="organize" then
        if addon.AccountItemsUI and addon.AccountItemsUI.OpenTab then UI.Close(); addon.AccountItemsUI.OpenTab("organize"); return true end
        return nil,"inventory_unavailable"
    end
    if operation=="forget" and inv then
        local guid=inventoryInfo("inventory.pick")
        if type(guid)~="string" or guid=="" then return nil,"inventory_none" end
        local ok=inv.Forget(guid); inventoryPick=nil; UI.Refresh()
        return ok and true or nil,ok and nil or "inventory_none"
    end
    return nil,"unknown_action"
end
function UI.EditMode()
    if not addon.EditMode then return nil,"edit_mode_unavailable" end
    return addon.EditMode.Open()
end
local function profileInfo(key)
    local profiles=services.Profiles
    if not profiles then return nil end
    local state=specFixture or profiles.SpecState()
    if key=="profiles.auto" then return state.enabled end
    if key=="profiles.notice" then return state.notice end
    if key=="profiles.bound" then return state.bound end
    if key=="profiles.manual" then return not state.enabled end
    if key=="profiles.specs" then return state.specs end
    local id=key:match("^profiles%.link%.(%d+)$")
    if id then return state.links[tonumber(id)] or "" end
    if key=="profiles.active" or key=="profiles.name" then return specFixture and "Solo" or profiles.Active() end
    if key=="profiles.list" or key=="profiles.links" then
        local values={}
        if key=="profiles.links" then values[1]={value="",text="Sem associação"} end
        local names=specFixture and {"Padrão","Grupo","Solo"} or profiles.List()
        for _,name in ipairs(names) do values[#values+1]={value=name,text=name} end
        return values
    end
    if key=="profiles.owner" then return not specFixture and profiles.IsOwn() and "own" or "shared" end
    if key=="profiles.owners" then
        return {{value="own",text=addon.Text.profileOwners.own},{value="shared",text=addon.Text.profileOwners.shared}}
    end
    if key=="profiles.renamable" or key=="profiles.deletable" then return profiles.Active()~=addon.Profiles.DEFAULT end
    if key=="profiles.code" then return specFixture and "" or profileState.code end
    if key=="profiles.status" then return specFixture and "" or profileState.status end
end
local function profileWrite(key,value)
    local profiles=services.Profiles
    if not profiles then return nil,"profile_unknown" end
    if specFixture then return nil,"option_disabled" end
    if key=="profiles.auto" then return profiles.SetAutomatic(value) end
    if key=="profiles.notice" then return profiles.SetNotice(value) end
    local id=key:match("^profiles%.link%.(%d+)$")
    if id then return profiles.LinkSpec(tonumber(id),value) end
    if key=="profiles.code" then
        if type(value)~="string" then return nil,"invalid_setting" end
        profileState.code=value; return true
    end
    if key=="profiles.use" then
        local ok,code=profiles.Use(value)
        return status(ok,code,string.format(addon.Text.profileApplied,tostring(value)))
    end
    if key=="profiles.owner" then
        local ok,code
        if value=="own" then ok,code=profiles.Own() else ok,code=profiles.Shared() end
        return status(ok,code,string.format(addon.Text.profileApplied,profiles.Active()))
    end
    if key=="profiles.rename" then
        local ok,code=profiles.Rename(value)
        return status(ok,code,string.format(addon.Text.profileApplied,profiles.Active()))
    end
    return nil,"unknown_field"
end
local function profileAction(operation,argument)
    local profiles=services.Profiles
    if not profiles then return nil,"profile_unknown" end
    local ok,code
    if operation=="export" then
        profileState.code=profiles.Export(); flags.profileStatus=true; profileState.status=addon.Text.profileExported
        flags.profileExport=true
        return true
    elseif operation=="import" then
        ok,code=profiles.Import(profileState.code)
        return status(ok,code,string.format(addon.Text.profileImported,profiles.Active()))
    elseif operation=="preset" then
        ok,code=profiles.Preset(argument)
        local title=argument
        for _,preset in ipairs(addon.Profiles.PRESETS) do if preset.id==argument then title=preset.title end end
        return status(ok,code,string.format(addon.Text.profilePreset,title))
    elseif operation=="create" then ok,code=profiles.Create()
    elseif operation=="copy" then ok,code=profiles.Copy()
    elseif operation=="restore" then ok,code=profiles.Restore()
    elseif operation=="delete" then ok,code=profiles.Delete()
    else return nil,"unknown_action" end
    return status(ok,code,string.format(addon.Text.profileApplied,profiles.Active()))
end
-- Pedido de seleção do código exportado (o livro seleciona o campo uma vez para Ctrl+C).
function UI.TakeExport()
    local value=flags.profileExport==true; flags.profileExport=nil; return value
end
function UI.Initialize(options)
    services=options
    local actions={
        ResetGlass=function(keys) return services.Settings.Reset(keys) end,
        -- Toda operação de perfil refaz o livro: o resultado aparece no próprio capítulo.
        Profile=function(operation,argument)
            local ok,code=profileAction(operation,argument); UI.Refresh(); return ok,code
        end,
        EditMode=UI.EditMode,
        OpenChapter=UI.Select,
        Inventory=inventoryAction,
        ResetWindows=function() return addon.Window.Restore() end,
        ResetWindowSizes=function() return addon.Window.RestoreSize() end,
        ResetPieces=function()
            if not services.Profiles then return nil,"profile_unknown" end
            return services.Profiles.SetPieces({})
        end,
        Sync=function() UI.Close(); addon.Wow.RequestSync(); return true end,
        Diagnostics=function() flags.records=true; UI.Refresh(); return true end,
        Fonts=function()
            flags.fonts=true; fontReport={}; UI.Refresh()
            addon.FontAPI.Test(function(message)
                fontReport[#fontReport+1]=message; addon.Wow.Print(message); UI.Refresh()
            end)
            return true
        end,
    }
    book=addon.ConfigurationBook.New({Registry=addon.ConfigurationCatalog,Settings=options.Settings,
        CanAct=function() return not InCombatLockdown() end,
        IsTest=function() return specFixture~=nil or addon.SelfTestAPI and addon.SelfTestAPI.Running() end,
        IsVisible=function(key) return flags[key]==true end,
        ReadInfo=function(key)
            if key=="diagnostics.records" then return diagnosticText() end
            if key=="fonts.report" then return table.concat(fontReport,"\n") end
            if key=="about.version" then return addon.Wow.Version() end
            if key=="about.site" then return "gregson.com.br" end
            if key=="about.github" then return "https://github.com/ThiagoGregson/nerdwow_worldofwarcraft_addonLore" end
            if key=="about.credits" then return addon.Text.configCredits end
            if key=="bars.petRowFloor" then return addon.ActionBarsUI.RowFloor() end
            if key:find("^profiles%.") then return profileInfo(key) end
            if key:find("^inventory%.") then return inventoryInfo(key) end
            return options.ReadInfo(key)
        end,
        WriteInfo=function(key,value)
            if key=="inventory.pick" then inventoryPick=value; UI.Refresh(); return true end
            if key=="inventory.guildScope" then
                local o=addon.BankOrganizerAPI
                local ok=o and (value=="own" or value=="shared") and o.SetGuildOwn(value=="own")
                UI.Refresh()
                return ok==true
            end
            if key=="inventory.guildMode" then
                local o=addon.BankOrganizerAPI
                local ok=o and o.SetGuildMode(nil,value)
                UI.Refresh()
                return ok==true
            end
            local ok,code=profileWrite(key,value)
            -- A digitação no campo do código não refaz o livro (o EditBox mantém foco e cursor).
            if key~="profiles.code" then UI.Refresh() end
            return ok,code
        end,
        AfterReset=function() if services.Profiles then services.Profiles.SetPieces({}) end end,
        ConfirmAction=function(kind,callback) if view then view.Confirm(callback,kind) end end,
        Action=function(id) return addon.ConfigurationCatalog.RunAction(id,actions) end})
    -- 0.55.0 (Roadmap 3.12): a página aberta, por perfil; capítulo que não existe mais é ignorado (book.Select recusa).
    addon.Window.Keep("bookWindow",{settings=options.Settings,shown=UI.IsOpen,
        save=function() return {page=book.Chapter()} end,
        load=function(map) if type(map.page)=="string" then book.Select(map.page) end end})
    safe(UI.Register,"configuration_register")()
end
function UI.Register()
    if canvas then return true end
    local api=Settings
    if type(api)~="table" or type(api.RegisterCanvasLayoutCategory)~="function" then
        if UIParent and type(C_AddOns.LoadAddOn)=="function" and not InCombatLockdown() then
            C_AddOns.LoadAddOn("Blizzard_Settings"); api=Settings
        end
    end
    if type(api)~="table" or type(api.RegisterCanvasLayoutCategory)~="function" then
        if UIParent then addon.DiagnosticAPI.Record("interface","settings_api_unavailable",{message="settings_api_unavailable"},{stage="configuration_register"}) end
        return false
    end
    canvas=CreateFrame("Frame",nil,UIParent); canvas:Hide()
    local title=canvas:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    title:SetPoint("TOPLEFT",canvas,"TOPLEFT",24,-24); title:SetText("NerdWow")
    local description=canvas:CreateFontString(nil,"OVERLAY","GameFontHighlight")
    description:SetPoint("TOPLEFT",title,"BOTTOMLEFT",0,-14); description:SetWidth(480)
    description:SetJustifyH("LEFT"); description:SetText(addon.Text.configCanvas)
    local button=CreateFrame("Button",nil,canvas,"UIPanelButtonTemplate")
    button:SetSize(180,28); button:SetPoint("TOPLEFT",description,"BOTTOMLEFT",0,-20)
    button:SetText(addon.Text.configOpen); button:SetScript("OnClick",UI.Open)
    canvas:SetScript("OnShow",UI.Open)
    local category=api.RegisterCanvasLayoutCategory(canvas,"NerdWow")
    api.RegisterAddOnCategory(category)
    return true
end
-- Atalho do jogo (0.25.0): Bindings.xml, na raiz do addon (o cliente o lê sozinho, fora do TOC), declara a ação
-- NERDWOW_ADDON_MENU na seção BINDING_HEADER_NERDWOW de Opções › Atalhos, sem tecla padrão. O painel lê os nomes nas
-- globais BINDING_*; a ação chama a global NerdWow_ToggleAddonMenu, que abre ou fecha o livro.
BINDING_HEADER_NERDWOW="NerdWow"
BINDING_NAME_NERDWOW_ADDON_MENU="Abrir o menu do addon"
function NerdWow_ToggleAddonMenu() return UI.Toggle() end
