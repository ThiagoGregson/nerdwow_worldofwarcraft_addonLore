local t=...
local test,equal=t.test,t.equal
local function visible(object)
    while object do if not object.shown or object.alpha==0 then return false end; object=object.parent end
    return true
end
local function scene(asynchronous)
    local n=t.core(); local r=t.surfaces.renderer(n,asynchronous)
    local s={n=n,r=r,messages={},records={},sync=0,version="test-toc",map=84,faction="Alliance",nativeCategories=0}
    local settings,root=n.Settings.Open(nil); s.settings,s.root=settings,root
    -- 0.18.0: perfis sobre a mesma raiz e o modo de edição, como no Bootstrap.
    s.profiles=n.Profiles.Open(root,settings)
    n.Wow={Version=function() return s.version end,Print=function(message) s.messages[#s.messages+1]=message end,
        FormatTime=function(timestamp) return "2026-11-20 18:25:43 UTC" end,RequestSync=function() s.sync=s.sync+1 end}
    r.env.InCombatLockdown=function() return s.combat==true end
    r.env.GetCurrentKeyBoardFocus=function() return r.focus end
    r.env.C_Map={GetBestMapForUnit=function() return s.map end}
    r.env.UnitFactionGroup=function() return s.faction end
    r.env.C_AddOns={}
    r.env.Settings={RegisterCanvasLayoutCategory=function(canvas,name)
        equal(name,"NerdWow"); s.canvas=canvas; return {id="native-nerdwow"}
    end,RegisterAddOnCategory=function(category) equal(category.id,"native-nerdwow"); s.nativeCategories=s.nativeCategories+1 end}
    r.env.C_Texture={GetAtlasInfo=function() return {} end}
    s.cursor={0,0}; r.env.GetCursorPosition=function() return s.cursor[1],s.cursor[2] end
    t.loadModule("Integration/Dialogue.lua",n,r.env)
    t.loadModule("Integration/BookStamp.lua",n,r.env)
    t.loadModule("Integration/ThemeArt.lua",n,r.env)
    t.loadModule("Integration/Window.lua",n,r.env)
    t.loadModule("Integration/ConfigurationView.lua",n,r.env)
    t.loadModule("Integration/Configuration.lua",n,r.env)
    t.loadModule("Integration/EditMode.lua",n,r.env)
    n.ConversationPlatform={Defer=function(callback,delay) if asynchronous then r.after(delay or 0,callback) end; return true end}
    n.DiagnosticAPI.Bind(function(entry) s.records[#s.records+1]=entry end)
    s.info={['journal.total']=1284,['journal.pending']=37,['journal.last']="18:25:43 UTC",['journal.limit']="5000"}
    s.diagnostics={}
    n.EditMode.Initialize({Settings=settings,Profiles=s.profiles})
    n.ConfigurationUI.Initialize({Settings=settings,Profiles=s.profiles,ReadInfo=function(key) return s.info[key] end,
        Diagnostics=function() return s.diagnostics end})
    settings.Subscribe(function() n.ConfigurationUI.Refresh() end)
    -- Texto visível sem os códigos de cor (o título do Nerdistórias é iridescente, letra a letra).
    local function plain(value) return type(value)=="string" and (value:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) or value end
    function s.region(text)
        for _,region in ipairs(r.regions) do if (region.text==text or plain(region.text)==text) and visible(region) then return region end end
    end
    function s.button(text)
        for _,region in ipairs(r.regions) do if region.text==text and region.parent.kind=="Button" and visible(region) then return region.parent end end
    end
    function s.frame()
        if n.ConfigurationUI.Surface() then return n.ConfigurationUI.Surface() end
        -- Criação interrompida: o quadro que cobre a tela e já teve o teclado desligado.
        for _,frame in ipairs(r.frames) do if frame.all==r.env.UIParent and frame.keyboard~=nil then return frame end end
    end
    function s.open()
        local opened=n.ConfigurationUI.Open()
        assert(opened,t.serialize(s.records).." / "..table.concat(s.messages,"; ")); equal(s.nativeCategories,1)
        if asynchronous then r.advance(.2) end
        local root=s.frame(); if root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end
        return root
    end
    function s.select(title)
        local button=assert(s.button(title)); button.scripts.OnClick(button)
        -- Virar a página (0,4 s): a animação termina antes das verificações.
        local root=s.frame(); if root and root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end
    end
    function s.control(id,kind)
        for _,frame in ipairs(r.frames) do if frame.kind==kind and frame.parent and frame.parent.spec and frame.parent.spec.id==id and visible(frame) then return frame end end
    end
    return s
end

-- 0.58.0: o print organizador_aba da 0.57.1 pegou o Organizador no lugar arrastado pelo jogador. Enquanto o autoteste
-- roda, a camada efetiva ignora o lugar e o tamanho das janelas que ainda são os do jogador, e o lugar do minimapa, dos
-- cantos e das notificações (o espaço de referência); o que o autoteste grava vale; desligada, tudo volta como estava.
test("autoteste: camada de teste põe as janelas no padrão, mantém o que o teste grava e devolve o jogador no fim",function()
    local s=scene()
    local W=s.n.Window
    local player={bankOrganizer={x=-24.43,y=-23.37,w=900,h=600,alpha=80},aboutWindow={x=10,y=20},accountItems={w=1,h=1},
        minimap={x=-5,y=-6,w=220,h=220},notifications={x=-40,y=200,w=360,h=500},cornerLeft={x=3,y=4}}
    equal(W.TestLayerOn(),false)
    equal(W.Effective(player),player,"camada mudou sem o autoteste")
    W.UseTestLayer(player)
    equal(W.TestLayerOn(),true)
    local view=W.Effective(player)
    equal(view.bankOrganizer.x,nil); equal(view.bankOrganizer.y,nil); equal(view.bankOrganizer.w,nil); equal(view.bankOrganizer.h,nil)
    equal(view.bankOrganizer.alpha,80,"outras preferências da peça")
    equal(view.aboutWindow.x,nil); equal(view.accountItems.w,nil)
    equal(view.minimap.x,nil); equal(view.minimap.w,220,"tamanho do minimapa é preferência, não lugar")
    equal(view.notifications.x,nil); equal(view.notifications.w,nil,"tamanho do histórico do jogador")
    equal(view.cornerLeft.x,nil)
    equal(player.bankOrganizer.x,-24.43,"a camada do jogador foi alterada")
    -- O autoteste grava a janela reduzida: o valor novo, diferente do jogador, vale.
    local saved={bankOrganizer={w=1,h=1},aboutWindow={x=10,y=20}}
    view=W.Effective(saved)
    equal(view.bankOrganizer.w,1); equal(view.aboutWindow.x,nil)
    W.UseTestLayer(nil)
    equal(W.TestLayerOn(),false)
    equal(W.Effective(player).bankOrganizer.x,-24.43)
end)

test("vidro valida limites e enumeração, guarda por perfil e restaura só suas duas opções",function()
    local s=scene()
    local h=s.settings
    equal(h.Read("glassOpacity"),88); equal(h.Read("glassFrost"),"medium")
    for _,bad in ipairs({-1,101,2.5,0/0,math.huge,"80"}) do equal(h.Set("glassOpacity",bad),nil) end
    equal(h.Set("glassFrost","invalid"),nil)
    local original=s.profiles.Active()
    assert(h.Apply({glassOpacity=0,glassFrost="off"}))
    assert(s.profiles.Create("Exemplo")); assert(s.profiles.Use("Exemplo"))
    assert(h.Apply({glassOpacity=100,glassFrost="strong",fairyDust=false}))
    s.open(); s.select("Temas")
    assert(s.region("Opacidade do vidro")); assert(s.region("Intensidade do fosco"))
    local restore=assert(s.button("Restaurar")); restore.scripts.OnClick(restore)
    equal(h.Read("glassOpacity"),88); equal(h.Read("glassFrost"),"medium"); equal(h.Read("fairyDust"),false)
    assert(s.profiles.Use(original)); equal(h.Read("glassOpacity"),0); equal(h.Read("glassFrost"),"off")
    assert(h.Set("theme","horde")); equal(s.region("Opacidade do vidro"),nil); equal(s.region("Intensidade do fosco"),nil)
    s.n.ConfigurationUI.Close(); s.combat=true
    local count=#s.r.frames
    equal(s.n.ConfigurationUI.Open(),true); equal(#s.r.frames,count)
    local unopened=scene(); unopened.combat=true
    local initial=#unopened.r.frames
    equal(unopened.n.ConfigurationUI.Open(),false); equal(#unopened.r.frames,initial)
end)

test("esquema declarativo migra valores 0.7.2 sem avisar campos ausentes nem perder extras",function()
    local n=t.core(); local legacy={schemaVersion=1,minimapHidden=true,minimapAngle=358.5,dialogEnabled=false,extension={keep="sim"}}
    local h,root,repaired=n.Settings.Open(legacy)
    equal(root,legacy); equal(#repaired,0); equal(h.Read("themeAuto"),false); equal(h.Read("theme"),"nerdistorias"); equal(h.Read("speechSpeed"),60); equal(h.Read("numberHotkeys"),true)
    equal(root.minimapHidden,true); equal(root.minimapAngle,358.5); equal(root.dialogEnabled,false); equal(root.extension.keep,"sim")
    local _,resumed,issues=n.Settings.Open(t.roundtrip(root)); equal(t.serialize(resumed),t.serialize(root)); equal(#issues,0)
end)
test("theme legado da 0.16 migra sem aviso para themeAuto e tema fixo",function()
    -- "auto" era o padrão antigo: segue para o padrão da 0.22.0 (Nerdistórias fixo), como quem nunca escolheu.
    for _,case in ipairs({{"auto",false,"nerdistorias"},{"horde",false,"horde"},{"druid",false,"druid"}}) do
        local n=t.core(); local legacy={schemaVersion=1,theme=case[1],extension={keep="sim"}}
        local h,root,repaired=n.Settings.Open(legacy)
        equal(#repaired,0); equal(h.Read("themeAuto"),case[2]); equal(h.Read("theme"),case[3]); equal(root.extension.keep,"sim")
        local _,resumed,issues=n.Settings.Open(t.roundtrip(root)); equal(t.serialize(resumed),t.serialize(root)); equal(#issues,0)
    end
    -- Valor legado inválido continua sendo reparado (com aviso), como antes.
    local n=t.core(); local h,_,repaired=n.Settings.Open({schemaVersion=1,theme="automatic"})
    equal(#repaired,1); equal(repaired[1],"theme"); equal(h.Read("theme"),"nerdistorias"); equal(h.Read("themeAuto"),false)
end)
test("descritores validam todos os limites escolhas e booleanos sem mutação inválida",function()
    local n=t.core(); local h,root=n.Settings.Open(nil)
    for _,pair in ipairs({{"speechSpeed",19},{"speechSpeed",121},{"speechSpeed",60.5},{"speechSpeed",0/0},
        {"speechSpeed",math.huge},{"speechSpeed","60"},{"theme","automatic"},{"theme","auto"},{"theme",false},{"themeAuto","true"},{"numberHotkeys",1},{"dialogEnabled","false"}}) do
        local before=t.serialize(root); local ok,code=h.Set(pair[1],pair[2]); equal(ok,nil); equal(code,"invalid_setting"); equal(t.serialize(root),before)
    end
    for _,speed in ipairs({20,60,120}) do assert(h.Set("speechSpeed",speed)); equal(h.Read("speechSpeed"),speed) end
    for _,key in ipairs({"nerdistorias","quelthalas","alliance","horde","neutral","druid","hunter"}) do assert(h.Set("theme",key)) end
    assert(h.Set("themeAuto",false)); assert(h.Set("themeAuto",true))
    local before=t.serialize(root); equal(h.Set("unknown",true),nil); equal(h.Toggle("speechSpeed"),nil); equal(t.serialize(root),before)
end)
test("recuperação genérica altera somente campo inválido com padrão descrito uma vez",function()
    local n=t.core()
    for _,key in ipairs({"theme","speechSpeed","numberHotkeys"}) do
        local _,root=n.Settings.Open(nil); root.minimapAngle=17; root.dialogEnabled=false; root[key]={}
        local h,_,issues=n.Settings.Open(root); equal(#issues,1); equal(issues[1],key)
        equal(h.Read(key),n.Settings.Describe(key).default); equal(root.minimapAngle,17); equal(root.dialogEnabled,false)
    end
    local spec=n.Settings.Describe("theme"); spec.values[1].value="corromper"; equal(n.Settings.Describe("theme").values[1].value,"nerdistorias")
end)
test("novos campos recebem validação texto e restauração pela mesma via sem código de janela",function()
    local n=t.core(); local s=n.Settings
    assert(s.Register("note",{type="string",default="",maxLength=12,validate=function(value) return not value:find("|",1,true) end}))
    equal(s.Register("note",{type="string",default=""}),nil)
    equal(s.Register("bad",{type="number",default=60,min=20,max=40}),nil)
    local h,root=s.Open(nil); assert(h.Set("note","Memória")); equal(h.Set("note",string.rep("x",13)),nil); equal(h.Set("note","|texto"),nil)
    local changed=0; local unsubscribe=h.Subscribe(function(keys) changed=changed+1; equal(keys[1],"note"); equal(h.Read("note"),"") end)
    assert(h.Reset({"note"})); equal(changed,1); unsubscribe(); h.Set("note","Fim"); equal(changed,1)
    local before=t.serialize(root); equal(h.Reset({"note","unknown"}),nil); equal(t.serialize(root),before)
end)
test("registro ordena capítulos opções e entrega cópias com vínculos válidos",function()
    local n=t.core(); local r=n.ConfigurationRegistry.New(n.Settings)
    assert(r.RegisterChapter({id="b",order=2,title="B",description="Segundo"}))
    assert(r.RegisterChapter({id="a",order=1,title="A",description="Primeiro"}))
    assert(r.RegisterOption("a",{id="second",order=2,kind="switch",field="dialogEnabled",title="Cinema"}))
    assert(r.RegisterOption("a",{id="first",order=1,kind="slider",field="speechSpeed",title="Velocidade"}))
    equal(r.Chapters()[1].id,"a"); equal(r.Options("a")[1].id,"first")
    local copy=r.Options("a"); copy[1].field="unknown"; equal(r.Options("a")[1].field,"speechSpeed")
    equal(r.RegisterChapter({id="a",order=1,title="A",description=""}),nil)
    equal(r.RegisterOption("a",{id="bad",order=3,kind="slider",field="dialogEnabled",title="Tipo"}),nil)
    equal(r.RegisterOption("unknown",{id="bad"}),nil)
    equal(r.RegisterOption("a",{id="missing",order=3,kind="switch",field="unknown",title="Ausente"}),nil)
    equal(r.RegisterOption("a",{id="missing",order=3,kind="action",title="Ação"}),nil)
end)
test("chat configurações: livro altera perfil e oculta palavras no autoteste",function()
    local s=scene()
    s.open(); s.select("Chat")
    assert(s.region("Hora nas mensagens"))
    s.select("21:04:33")
    equal(s.settings.Read("chatTs"),"hms")
    local words=assert(s.control("chatWords","EditBox"))
    words:SetText("preferencia")
    words.scripts.OnEnterPressed(words)
    equal(s.settings.Read("chatWords"),"preferencia")
    s.n.SelfTestAPI={Running=function() return true end}
    s.n.ConfigurationUI.Refresh()
    equal(words:GetText(),"")
    equal(s.settings.Read("chatWords"),"preferencia")
end)

test("catálogo contém os vinte e um capítulos e placeholders inativos sem campos de etapas futuras",function()
    local n=t.core(); local r=n.ConfigurationCatalog; local chapters=r.Chapters()
    -- 0.21.0: grupos do índice da Tela 2 (Interface, História, Aparência, Conta) e o capítulo Temas.
    -- 0.23.0: capítulo Cantos (Configuration/CornerOptions.lua), depois de Propriedades e antes de Bolsa.
    local expected={"general","cards","center","pet","stance","visibility","map","party","chat","notifications","tooltip","corners","bag","dialogue","camera","character",
        "journal","themes","profiles","advanced","about"}
    equal(#chapters,#expected)
    for index,id in ipairs(expected) do equal(chapters[index].id,id) end
    local parts={[1]="Interface",[14]="História",[18]="Aparência",[19]="Conta"}
    for index,spec in ipairs(chapters) do equal(spec.part,parts[index]) end
    -- Temas: cartões (swatches) que ocupam a linha, Pó de fada e Automático.
    local options=r.Options("themes"); equal(options[1].field,"theme"); equal(options[1].swatches,true); equal(options[1].fullWidth,true)
    equal(options[2].field,"fairyDust"); equal(options[3].field,"themeAuto")
    equal(chapters[16].title,"Personagem")
    equal(#r.Options("chat"),16)
    for _,id in ipairs({"cards","party","tooltip"}) do
        local chapter; for _,spec in ipairs(chapters) do if spec.id==id then chapter=spec end end
        equal(chapter.soon,true)
        for _,option in ipairs(r.Options(id)) do equal(option.soon,true); equal(option.field,nil) end
    end
    local pet=r.Options("pet")
    equal(#pet,2)
    equal(pet[1].field,"petBar"); equal(pet[1].group,"Exibição"); assert(pet[1].description:find("atalhos",1,true))
    local spec=n.Settings.Describe("petBar")
    equal(spec.default,"on"); equal(spec.profile,true); equal(#spec.values,2)
    -- Posição tem um único lugar aprovado: aparece marcada e desabilitada, sem campo salvo.
    equal(pet[2].field,nil); equal(pet[2].readOnly,true); equal(pet[2].soon,false); equal(#pet[2].values,1)
    local stance=r.Options("stance")
    equal(#stance,3); equal(stance[1].field,"stanceBar"); assert(stance[1].description:find("atalhos do jogo continuam",1,true))
    equal(n.Settings.Describe("stanceBar").default,"on"); equal(n.Settings.Describe("stanceBar").profile,true)
    equal(stance[2].readOnly,true); equal(stance[3].kind,"action"); equal(stance[3].button,"Ver a linha Mascote")
    equal(#r.Options("visibility"),9)
    equal(r.Options("visibility")[1].group,"Esmaecer")
    equal(r.Options("visibility")[6].group,"Volta e transição")
    equal(r.Options("center")[1].field,"actionBarsEnabled")
    equal(r.Options("center")[2].field,"actionRows")
    equal(n.Settings.Describe("actionRows").default,"3")
    for _,key in ipairs({"barTextPlayerHealth","barTextPlayerPower","barTextTargetHealth","barTextTargetPower"}) do
        local spec=n.Settings.Describe(key)
        assert(spec.profile); equal(spec.default,"both"); equal(#spec.values,7)
    end
    for key,value in pairs({barTextNumbers="short",barTextPosition="sides"}) do
        local spec=n.Settings.Describe(key)
        assert(spec.profile); equal(spec.default,value)
    end
    local legacy,root=n.Settings.Open({schemaVersion=1,profiles={Antigo={values={actionRows="2"}}}})
    local profiles=n.Profiles.Open(root,legacy)
    assert(profiles.Use("Antigo"))
    equal(legacy.Read("actionRows"),"2")
    equal(legacy.Read("targetExtras"),false)
    for i=1,3 do
        local prefix="actionRow"..i
        equal(legacy.Read(prefix.."Scale"),100)
        equal(legacy.Read(prefix.."Gap"),100)
        equal(legacy.Read(prefix.."Keys"),true)
        equal(legacy.Read(prefix.."Empty"),"game")
        equal(legacy.Read(prefix.."Fade"),"follow")
    end
    assert(not legacy.Set("actionRow1Scale",71))
    assert(not legacy.Set("actionRow2Gap",301))
    assert(legacy.Apply({actionRow1Scale=70,actionRow2Gap=300,actionRow3Keys=false,actionRow2Empty="hide",actionRow3Fade="pin"}))
    assert(profiles.Shared())
    equal(legacy.Read("actionRow1Scale"),100)
    equal(legacy.Read("actionRow2Empty"),"game")
    assert(profiles.Use("Antigo"))
    equal(legacy.Read("actionRow1Scale"),70)
    equal(legacy.Read("actionRow2Gap"),300)
    equal(legacy.Read("actionRow3Keys"),false)
    equal(legacy.Read("actionRow2Empty"),"hide")
    equal(legacy.Read("actionRow3Fade"),"pin")
    -- Linha Mascote: limites do mockup e padrões. O perfil antigo fica marcado para ler o valor do jogo uma vez.
    equal(legacy.Read("petEmptyRead"),false)
    for field,value in pairs({petRowScale=100,petRowGap=100,petRowKeys=true,petRowEmpty="hide",petRowFade="follow"}) do
        equal(legacy.Read(field),value); equal(n.Settings.Describe(field).profile,true)
    end
    assert(not legacy.Set("petRowScale",65) and not legacy.Set("petRowScale",135) and not legacy.Set("petRowScale",72))
    assert(not legacy.Set("petRowGap",325) and not legacy.Set("petRowGap",30) and not legacy.Set("petRowEmpty","game"))
    assert(legacy.Apply({petRowScale=130,petRowGap=300,petRowKeys=false,petRowEmpty="show",petRowFade="pin",stanceBar="off"}))
    local code=profiles.Export()
    assert(#code<n.Profiles.CODE_MAX*.9,"código de perfil perto do limite")
    local decoded=n.Profiles.Decode(code)
    assert(decoded)
    equal(decoded.actionRow1Scale,70)
    equal(decoded.actionRow2Gap,300)
    equal(decoded.actionRow3Keys,false)
    equal(decoded.actionRow2Empty,"hide")
    equal(decoded.actionRow3Fade,"pin")
    equal(decoded.petRowScale,130); equal(decoded.petRowGap,300); equal(decoded.petRowKeys,false)
    equal(decoded.petRowEmpty,"show"); equal(decoded.petRowFade,"pin"); equal(decoded.stanceBar,"off")
    -- Um código da 0.84.0, sem os campos novos, não apaga as escolhas do perfil que o recebe.
    assert(profiles.Import(n.Profiles.Encode({actionRow1Scale=70,actionRow3Fade="pin"},{})))
    equal(legacy.Read("petRowScale"),130); equal(legacy.Read("stanceBar"),"off")
    -- Um perfil criado agora nasce com a escolha do NerdWow. O marcado continua marcado depois de reabrir.
    assert(profiles.Create("Novo")); equal(legacy.Read("petEmptyRead"),true); equal(legacy.Read("petRowScale"),100)
    local again=n.Settings.Open(root)
    local reopened=n.Profiles.Open(root,again)
    assert(reopened.Use("Antigo")); equal(again.Read("petEmptyRead"),false); equal(again.Read("petRowScale"),130)
    assert(reopened.Use("Novo")); equal(again.Read("petEmptyRead"),true)
    legacy,profiles=again,reopened; assert(profiles.Use("Antigo"))
    equal(legacy.Read("barTextPlayerHealth"),"both")
    equal(legacy.Read("barTextTargetPower"),"both")
    equal(legacy.Read("barTextNumbers"),"short")
    equal(legacy.Read("barTextPosition"),"sides")
    assert(legacy.Apply({barTextTargetPower="deficit",barTextPosition="center"}))
    assert(profiles.Shared())
    equal(legacy.Read("barTextTargetPower"),"both")
    assert(profiles.Use("Antigo"))
    equal(legacy.Read("barTextTargetPower"),"deficit")
    equal(legacy.Read("barTextPosition"),"center")
    for _,id in ipairs({"playerFrameEnabled","targetFrameEnabled"}) do
        local own; for _,spec in ipairs(r.Options("center")) do if spec.id==id then own=spec end end
        equal(own.kind,"switch"); equal(own.soon,false)
        equal(n.Settings.Describe(id).default,true); equal(n.Settings.Describe(id).profile,true)
    end
    for _,spec in ipairs(r.Options("character")) do
        if spec.id=="name" or spec.id=="title" then equal(spec.soon,true); equal(spec.field,nil)
        else equal(spec.soon,false); equal(n.Settings.Describe(spec.field).profile,true) end
    end
    for _,spec in ipairs(r.Options("camera")) do equal(spec.soon,false); assert(spec.field) end
    equal(n.Settings.Describe("windowScale"),nil); equal(n.Settings.Describe("rpName"),nil)
    -- 0.24.0: Notificações é capítulo real (Configuration/NotificationOptions.lua), com 16 campos de perfil.
    local notifications; for _,spec in ipairs(chapters) do if spec.id=="notifications" then notifications=spec end end
    equal(notifications.soon,nil); equal(notifications.title,"Notificações")
    for _,option in ipairs(r.Options("notifications")) do assert(option.kind=="info" or option.field,option.id) end
    -- 0.26.0: Minimapa é capítulo real (Configuration/MinimapOptions.lua), sem opção em breve. 0.26.2: 14 campos de perfil
    -- (saiu "Ondas no sinal", minimapPing; o sinal é o nativo).
    local map; for _,spec in ipairs(chapters) do if spec.id=="map" then map=spec end end
    equal(map.soon,nil); equal(map.title,"Minimapa")
    local mapFields=0
    for _,option in ipairs(r.Options("map")) do assert(option.field,option.id); equal(option.soon,false); mapFields=mapFields+1
        equal(n.Settings.Describe(option.field).profile,true) end
    equal(mapFields,14)
    local fields=r.Fields(); equal(#fields,142)
    local count=0
    for _,option in ipairs(r.Options("center")) do
        if option.field and option.field:match("^actionRow%d") then
            assert(not option.soon and n.Settings.Describe(option.field).profile)
            count=count+1
        end
    end
    equal(count,15)
    for _,field in ipairs(fields) do assert(field~="minimapAngle" and field~="schemaVersion") end
end)
-- 0.85.0: as linhas 1 a 3 estavam fora da página desde a 0.77.0. A condição de visibilidade nunca recebia valor.
test("livro mostra os ajustes por linha, a linha Mascote e o caminho da página de posturas",function()
    local s=scene()
    s.open(); s.select("Barra de posturas")
    assert(s.region("Tamanho, teclas e esmaecer") and s.region("Ocultar"))
    local go=assert(s.button("Ver a linha Mascote")); go.scripts.OnClick(go)
    local root=s.frame(); if root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end
    assert(s.region("Usar as barras de ação do NerdWow"),"a página Barras de ação não abriu")
    for _,id in ipairs({"actionRow1Scale","actionRow3Gap","petRowScale","petRowGap"}) do assert(s.control(id,"Slider"),id) end
    assert(s.region("Tamanho mínimo")==nil)
    s.n.ActionBarsUI={RowFloor=function() return "O botão parou em 32 px, a menor área de clique." end}
    s.n.ConfigurationUI.Refresh()
    assert(s.region("O botão parou em 32 px, a menor área de clique."))
    s.settings.Set("actionBarsEnabled",false); s.n.ConfigurationUI.Refresh()
    equal(s.control("petRowScale","Slider"),nil); equal(s.control("actionRow1Scale","Slider"),nil)
end)
test("livro revalida ações em combate e nunca escreve ou executa opção em breve",function()
    local n=t.core(); local h,root=n.Settings.Open(nil); local combat,calls=false,0
    local b=n.ConfigurationBook.New({Registry=n.ConfigurationCatalog,Settings=h,CanAct=function() return not combat end,
        ReadInfo=function() return 1 end,IsVisible=function() return false end,Action=function() calls=calls+1; return true end,ConfirmReset=function() end})
    b.Select("character"); equal(b.Write("name","Nome"),nil); equal(root.rpName,nil)
    b.Select("journal"); equal(b.Snapshot().options[4].enabled,true); combat=true
    equal(b.Activate("sync"),nil); equal(calls,0); equal(b.Snapshot().options[4].enabled,false)
    combat=false; assert(b.Activate("sync")); equal(calls,1)
end)
test("restaurar sem confirmação afeta só campos editáveis do livro preservando posição extras e diário",function()
    local n=t.core(); local h,root=n.Settings.Open(nil); root.minimapAngle=17; root.extension="guardar"
    h.Set("theme","horde"); h.Set("speechSpeed",20); h.Set("numberHotkeys",false); h.Set("minimapHidden",true)
    local batches,after=0,0
    -- 0.19.0: como no mockup, Restaurar padrões aplica direto e o carimbo avisa.
    local b=n.ConfigurationBook.New({Registry=n.ConfigurationCatalog,Settings=h,AfterReset=function() after=after+1 end})
    h.Subscribe(function(keys) batches=batches+1; equal(#keys,4) end)
    assert(b.RequestReset()); equal(after,1)
    equal(batches,1); equal(root.minimapAngle,17); equal(root.extension,"guardar")
    equal(root.theme,"nerdistorias"); equal(root.themeAuto,false); equal(root.speechSpeed,60); equal(root.numberHotkeys,true); equal(root.minimapHidden,false)
end)
test("temas fixos prevalecem e automático mantém zona facção e neutro por contexto",function()
    local themes=t.core().DialogueThemes
    for _,fixed in ipairs({"alliance","horde","quelthalas","neutral"}) do equal(themes.Resolve({mapID=2395},{faction="Horde"},fixed).key,fixed) end
    equal(themes.Resolve({mapID=2395},{faction="Alliance"},"auto").key,"quelthalas")
    equal(themes.Resolve({mapID=84},{faction="Alliance"},"auto").key,"alliance")
    equal(themes.Resolve(nil,{faction="Horde"},"auto").key,"horde"); equal(themes.Resolve(nil,nil,"auto").key,"neutral")
    for _,fixed in ipairs({"druid","hunter"}) do equal(themes.Resolve({mapID=2395},{faction="Horde"},fixed).key,fixed) end
    -- Zonas próprias vencem a facção do NPC: Clareira da Lua, Bosque Onírico e Tenda Tirocerto.
    for _,pair in ipairs({{80,"druid"},{747,"druid"},{1468,"druid"},{739,"hunter"},{110,"quelthalas"},{2393,"quelthalas"}}) do
        equal(themes.Resolve({mapID=pair[1]},{faction="Alliance"}).key,pair[2])
    end
end)
test("sete temas como dados: tokens do nerdwow.css completos, brasão e preferência fixa",function()
    local themes=t.core().DialogueThemes
    equal(#themes.ORDER,7); equal(#themes.Crests(),7); equal(themes.ORDER[1],"nerdistorias")
    local keys={"cover1","cover2","seal","secondary","accent","glow","ink","inkSoft","metal","metalHi","metalLo","seam","tray",
        "crest","paperInk","paperInkStrong","paperInkSoft","paperLine","onSeal","night"}
    local glass=0
    for _,key in ipairs(themes.ORDER) do
        local theme=themes.Resolve(nil,nil,key); equal(theme.key,key); equal(theme.name,themes.NAMES[key])
        for _,field in ipairs(keys) do
            assert(theme[field]~=nil,key.."."..field)
            if type(theme[field])=="string" and field~="crest" then assert(theme[field]:match("^%x%x%x%x%x%x$"),key.."."..field) end
        end
        if theme.glass then glass=glass+1 end
        -- Resolve devolve cópias: alterar o resultado não contamina o próximo.
        theme.seal="000000"; if theme.crestCoords then theme.crestCoords[2]=9 end
        local again=themes.Resolve(nil,nil,key); assert(again.seal~="000000")
        if again.crestCoords then assert(again.crestCoords[2]<=1) end
    end
    equal(glass,1); equal(themes.Resolve(nil,nil,"nerdistorias").glass,true)
    -- Efeitos do vidro (aro iridescente, estrelas, pó): fx1..fx4 só no Nerdistórias.
    for _,field in ipairs({"fx1","fx2","fx3","fx4"}) do assert(themes.Resolve(nil,nil,"nerdistorias")[field]:match("^%x%x%x%x%x%x$"),field) end
    equal(themes.Fixed({themeAuto=true,theme="horde"}),nil); equal(themes.Fixed({themeAuto=false,theme="horde"}),"horde")
    equal(themes.Fixed({themeAuto=false,theme="auto"}),nil); equal(themes.Fixed({theme="druid"}),"druid"); equal(themes.Fixed(nil),nil)
    equal(themes.Mix("000000","ffffff",0),"000000"); equal(themes.Mix("000000","ffffff",1),"ffffff")
end)
test("velocidade declarada altera fala e mudança durante reprodução preserva prefixo e fração",function()
    local n=t.core(); local text=string.rep("Memorias de Azeroth. ",100)
    local speech=n.Conversation.NewSpeech(text,20); local a=speech.Advance(.525); equal(#a,10)
    assert(speech.SetSpeed(120)); equal(speech.GetText(),a)
    local b=speech.Advance(.05); equal(#b,16); equal(b:sub(1,#a),a)
    equal(speech.SetSpeed(0),nil); equal(speech.SetSpeed(math.huge),nil)
    local fast=n.Conversation.NewSpeech(text,120); local slow=n.Conversation.NewSpeech(text,20)
    assert(#fast.Advance(.1)>#slow.Advance(.1)); equal(n.Conversation.NewSpeech(text,0),nil)
end)
test("atalhos numéricos desligados preservam espaço Esc clique e dicas de ação",function()
    local n=t.core(); local r=t.surfaces.renderer(n); local p=t.surfaces.platform(n)
    local m={moment="GOSSIP",text="Uma memória antiga de Azeroth que ainda precisa ser contada.",options={{index=1,optionID=7,text="Conte mais."}}}
    local c=n.ConversationController.New({GetModel=function() return m end,GetPreferences=function() return {numberHotkeys=false,speechSpeed=20,theme="horde"} end,
        IsEnabled=function() return true end,View=n.ConversationView,Platform=p.api,Report=function() error("falha") end})
    c.Refresh(); equal(c.Key("1"),false); equal(p.action,nil); equal(c.Key("SPACE"),true)
    c.Choose(1); equal(p.action,"SelectOption"); c.Refresh(); equal(c.Key("ESCAPE"),true); equal(p.action,"CloseGossip")
    local view=assert(n.Conversation.Build(m)); view.numberHotkeys=false
    assert(not n.Conversation.Hint(view,false):find("1–9",1,true))
end)
test("renderer abre a janela da Tela 2 com marca busca índice em grupos rodapé e dezesseis capítulos",function()
    local s=scene(); local root=s.open(); equal(root.keyboard,true)
    assert(s.region("NerdWow")); assert(s.region("Configurações · interface e aparência")); assert(s.region("Buscar opção…"))
    -- Rodapé da Tela 2: salvo, perfil e as três ações.
    assert(s.button("Modo de edição")); assert(s.button("Restaurar padrões")); assert(s.button("Concluir"))
    assert(s.region("Configurações salvas automaticamente")); assert(s.region("Perfil:")); assert(s.region(s.profiles.Active()))
    -- Índice em grupos (caixa alta) com contador por capítulo.
    for _,part in ipairs({"INTERFACE","HISTÓRIA","APARÊNCIA","CONTA"}) do assert(s.region(part),part) end
    local general=s.button("Geral"); equal(general.current,true); assert(general.count.text:match("^%d+$"))
    -- Capítulo sem opções com efeito: "em breve" na pílula, nunca "0" (0.22.0).
    equal(s.button("Personagem e alvo").count.text,"em breve")
    for _,title in ipairs({"Personagem e alvo","Ações e combate","Minimapa","Grupo","Notificações","Propriedades","Bolsa","Diálogo",
        "Câmera e interface","Personagem","Diário","Temas","Perfis","Avançado","Sobre","Geral"}) do
        local text=s.button(title).count.text
        assert(text=="em breve" or text:match("^[1-9]%d*$"),title..": "..text)
    end
    for _,id in ipairs({"Personagem e alvo","Ações e combate","Minimapa","Grupo","Notificações","Propriedades","Bolsa","Diálogo",
        "Câmera e interface","Personagem","Diário","Temas","Perfis","Avançado","Sobre","Geral"}) do
        s.select(id); assert(s.n.ConfigurationUI.IsOpen()); assert(#s.records==0,t.serialize(s.records)); equal(s.button(id).current,true)
    end
    -- Opção futura com selo "em breve" (Tamanho das janelas, no Geral).
    assert(s.region("EM BREVE"))
    -- Sem foco, cima e baixo trocam de capítulo; Esc fecha.
    local function key(name) root.scripts.OnKeyDown(root,name); if root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end end
    key("DOWN"); equal(s.button("Personagem e alvo").current,true); equal(root.propagate,false)
    key("UP"); equal(s.button("Geral").current,true)
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(s.n.ConfigurationUI.IsOpen(),false); equal(root.keyboard,false)
end)
test("busca sem acento percorre todos os capítulos e mostra aviso quando nada combina",function()
    local s=scene(); s.open(); local view=s.n.ConfigurationUI.View(); local search=view.Parts().search
    search:SetText("velocidade"); search.scripts.OnTextChanged(search,true)
    assert(s.control("speed","Slider")); equal(s.button("Geral").current,false)
    search:SetText("PO DE FADA"); search.scripts.OnTextChanged(search,true); assert(s.control("fairyDust","Button"))
    search:SetText("zzz inexistente"); search.scripts.OnTextChanged(search,true); assert(s.region("Nenhuma opção com esse nome."))
    search.scripts.OnEscapePressed(search); equal(search:GetText(),""); equal(s.button("Geral").current,true)
    equal(#s.records,0); s.n.ConfigurationUI.Close()
end)
test("controles do livro alteram os campos genéricos e cartão de tema atualiza imediatamente",function()
    local s=scene(); s.open()
    local toggle=s.control("minimap","Button"); toggle.scripts.OnClick(toggle); equal(s.root.minimapHidden,true)
    s.select("Diálogo"); local speed=s.control("speed","Slider"); speed.scripts.OnValueChanged(speed,95)
    equal(s.root.speechSpeed,95); equal(speed.output.text,"95"); equal(speed.mouse,true)
    local keys=s.control("numbers","Button"); keys.scripts.OnClick(keys); equal(s.root.numberHotkeys,false)
    -- Sete temas em cartões (.tgrid); escolher um desliga o automático.
    s.select("Temas"); assert(s.control("theme","Frame"))
    -- Todo texto visível é para o jogador: o cartão do Nerdistórias descreve o tema e marca o padrão (0.22.0).
    assert(s.region("Vidro e pó de fada · padrão")); assert(s.region("Couro e ouro velho"))
    for _,region in ipairs(s.r.regions) do
        if region.shown~=false and type(region.text)=="string" then assert(not region.text:lower():find("mockup",1,true),region.text) end
    end
    s.settings.Set("themeAuto",true); s.n.ConfigurationUI.Refresh()
    local horde=s.button("Horda"); equal(s.root.themeAuto,true); horde.scripts.OnClick(horde); equal(s.root.theme,"horde"); equal(s.root.themeAuto,false)
    equal(s.n.ConfigurationUI.View().Parts().theme,"horde")
    local glass=s.button("Nerdistórias"); glass.scripts.OnClick(glass); equal(s.root.theme,"nerdistorias")
    equal(s.n.ConfigurationUI.View().Parts().window.glass,true)
    equal(#s.records,0)
end)
test("restauração visual confirma ou cancela sem tocar ângulo e controles futuros ficam inativos",function()
    local s=scene(); s.root.minimapAngle=76; s.settings.Set("speechSpeed",100); s.open()
    -- Sem confirmação; o aviso do rodapé diz "Tudo voltou ao padrão".
    s.select("Restaurar padrões"); equal(s.root.speechSpeed,60); equal(s.root.minimapAngle,76)
    local stamped=false; for _,region in ipairs(s.r.regions) do if region.text=="Tudo voltou ao padrão" then stamped=true end end; assert(stamped)
    s.select("Câmera e interface"); local camera=s.control("camera","Button"); equal(camera.enabled,true); camera.scripts.OnClick(camera); equal(s.root.cameraEnabled,false)
    s.select("Personagem"); equal(s.control("name","EditBox").enabled,false)
end)
test("indicadores são reais e atualizam sem reabrir ou reiniciar animação e sincronizar revalida combate",function()
    local s=scene(); s.open(); s.select("Diário"); assert(s.region("1284")); assert(s.region("37")); assert(s.region("18:25:43 UTC")); assert(s.region("5000"))
    local update=s.frame().scripts.OnUpdate; s.info['journal.total']=1285; s.info['journal.pending']=38; s.n.ConfigurationUI.RefreshInfo()
    assert(s.region("1285")); assert(s.region("38")); equal(s.frame().scripts.OnUpdate,update)
    local sync=s.button("Sincronizar"); s.combat=true; sync.scripts.OnClick(sync); equal(s.sync,0)
    s.n.ConfigurationUI.RefreshInfo(); equal(sync.enabled,false); s.combat=false; s.n.ConfigurationUI.RefreshInfo()
    equal(sync.enabled,true); sync.scripts.OnClick(sync); equal(s.sync,1); equal(s.n.ConfigurationUI.IsOpen(),false)
end)
test("Sobre usa versão do TOC e GitHub selecionável para copiar sem abrir links",function()
    local s=scene(); s.open(); s.select("Sobre"); assert(s.region(s.version)); assert(s.region("gregson.com.br"))
    local edit=s.control("github","EditBox"); equal(edit.enabled,true); assert(edit.text:find("https://github.com/ThiagoGregson/",1,true))
    edit:SetFocus(); equal(edit.highlighted,true); edit:SetText("não alterar"); edit.scripts.OnTextChanged(edit,true)
    assert(edit.text:find("https://github.com/",1,true)); equal(s.root.github,nil)
    edit.scripts.OnEscapePressed(edit); equal(s.n.ConfigurationUI.IsOpen(),false)
end)
test("Avançado exibe registros seguros no livro e teste de fontes conserva as duas fases",function()
    local s=scene(true); s.diagnostics={{lastTimestamp=1,code="interface_error",count=2,version="0.7.2",message="causa original",context={stage="show"}}}
    s.open(); s.select("Avançado"); s.select("Ver registros")
    local found=false; for _,region in ipairs(s.r.regions) do if region.text and visible(region) and region.text:find("causa original",1,true) then found=true end end; assert(found)
    s.select("Testar"); s.r.drain()
    local loaded=false; for _,region in ipairs(s.r.regions) do if region.text and visible(region) and region.text:find("após verificação",1,true) then loaded=true end end; assert(loaded)
    equal(s.n.ConfigurationUI.IsOpen(),true); s.n.ConfigurationUI.Close()
end)
test("livro funciona em três proporções quatro escalas com texto extenso e rodapé fixo",function()
    for _,size in ipairs({{1920,1080},{3440,1440},{5120,1440}}) do for _,scale in ipairs({.64,.8,1,1.25}) do
        local s=scene(); s.r.parent:SetSize(size[1]/scale,size[2]/scale)
        s.diagnostics={{lastTimestamp=1,code="interface_error",count=1,version="0.7.2",message=string.rep("Uma mensagem extensa para ler com calma. ",100),context={}}}
        s.open(); s.select("Avançado"); local close=assert(s.button("Concluir")); local pos=close.points[1][4]
        s.select("Ver registros"); local scroll
        for _,frame in ipairs(s.r.frames) do if frame.kind=="ScrollFrame" and frame:GetVerticalScrollRange()>0 then scroll=frame end end
        assert(scroll); scroll.scripts.OnMouseWheel(scroll,-50); assert(scroll:GetVerticalScroll()>0)
        equal(close.points[1][4],pos); equal(#s.records,0)
        local l=assert(s.n.ConfigurationBook.Layout(size[1]/scale,size[2]/scale)); assert(l.width<size[1]/scale and l.height<size[2]/scale)
        s.n.ConfigurationUI.Close()
    end end
end)
test("espera por fonte do livro preserva observador e prazo abre fallback recuperável",function()
    local s=scene(true); local cinemaChanges=0
    s.n.FontAPI.Watch(function() cinemaChanges=cinemaChanges+1 end)
    s.r.fontBehavior=function(path) if path:find("NerdWow\\Fonts\\",1,true) and not s.r.loaded[path] then return {delay=.4} end end
    s.n.ConfigurationUI.Open(); equal(s.n.ConfigurationUI.IsOpen(),true); s.r.drain(); assert(cinemaChanges>0)
    if s.frame().scripts.OnUpdate then s.frame().scripts.OnUpdate(s.frame(),1) end
    assert(s.region("Geral")); equal(#s.records,0)
    s.n.ConfigurationUI.Close()
    s=scene(true); s.r.fontBehavior=function(path)
        if path:find("NerdWow\\Fonts\\",1,true) and not s.r.loaded[path] then return {delay=8} end
    end
    s.n.ConfigurationUI.Open(); s.r.advance(2.1); equal(s.n.ConfigurationUI.IsOpen(),true)
    if s.frame().scripts.OnUpdate then s.frame().scripts.OnUpdate(s.frame(),1) end
    assert(s.region("Geral")); assert(not s.region(s.n.Text.configLoading)); equal(s.frame().keyboard,true)
    for _,record in ipairs(s.records) do equal(record.code,"font_fallback") end
    s.r.drain(); equal(s.n.ConfigurationUI.IsOpen(),true)
    assert(s.region("Geral").font:find("NerdWow\\Fonts\\",1,true)); equal(#s.r.timers,0)
end)
test("entrada nativa usa API Settings e abre o mesmo livro sem duplicar categoria",function()
    local s=scene(); equal(s.nativeCategories,1); s.n.ConfigurationUI.Register(); equal(s.nativeCategories,1)
    s.canvas.scripts.OnShow(s.canvas); equal(s.n.ConfigurationUI.IsOpen(),true)
    s.n.ConfigurationUI.Close(); local openButton
    for _,f in ipairs(s.r.frames) do if f.parent==s.canvas and f.kind=="Button" then openButton=f end end
    openButton.scripts.OnClick(openButton); equal(s.n.ConfigurationUI.IsOpen(),true)
end)
test("comando e botão direito abrem Configurações e esquerdo conserva Sincronizar",function()
    local c=t.client(); local opens=0; c.namespace.ConfigurationUI.Open=function() opens=opens+1 end
    c.command("config"); equal(opens,1); c.start(); local before=t.serialize(c.saved())
    c.command(" CONFIG "); c.buttonEvent("OnMouseUp","RightButton",true); equal(opens,3); equal(c.popupRequests,0)
    c.buttonEvent("OnMouseDown","LeftButton"); c.buttonEvent("OnMouseUp","LeftButton",true); equal(c.popupRequests,1)
    equal(t.serialize(c.saved()),before); c.command("ajuda"); assert(c.messages[#c.messages]:find("/nerdwow config",1,true))
    c.buttonEvent("OnEnter"); assert(table.concat(c.tooltipLines,"\n"):find("Botão direito",1,true))
end)

test("preferências atualizam pergaminho aberto sem reiniciar fala animação ou recompensa",function()
    local s=t.parchment.scene("COMPLETE"); s.preferences={theme="horde",speechSpeed=20,numberHotkeys=false}
    s.c.Refresh(); local root=s.root(); root.scripts.OnUpdate(root,.3)
    equal(s.c.Key("2"),false); equal(s.button("Concluir").enabled,false)
    s.c.Choose(2); equal(s.button("Concluir").enabled,true)
    local update,alpha=root.scripts.OnUpdate,root.alpha
    local prefix
    for _,region in ipairs(s.r.regions) do
        if visible(region) and region.text and #region.text>1 and s.source.quest.rewardText:sub(1,#region.text)==region.text then prefix=region.text end
    end
    assert(prefix)
    local fill=s.button("Concluir").fill.fill; assert(math.abs(fill[1]-140/255)<.001)
    s.preferences={theme="alliance",speechSpeed=120,numberHotkeys=true}; s.c.Configure()
    equal(root.scripts.OnUpdate,update); equal(root.alpha,alpha); equal(s.button("Concluir").enabled,true)
    local same=false; for _,region in ipairs(s.r.regions) do if region.text==prefix then same=true end end; assert(same)
    equal(s.c.Key("1"),true); equal(s.button("Concluir").enabled,true)
    root.scripts.OnUpdate(root,.2); equal(s.reports,0); s.c.Close()
end)

test("tema automático do livro acompanha zona e facção e tema fixo ignora mudanças de contexto",function()
    local s=scene(); s.settings.Set("themeAuto",true); s.open() -- desligado por padrão desde a 0.22.0
    local function seal()
        local toggle=s.control("minimap","Button"); return toggle.wax.tint
    end
    local first=seal(); s.map=2395; s.n.ConfigurationUI.RefreshInfo(); local zone=seal(); assert(zone[1]~=first[1])
    s.map=84; s.faction="Horde"; s.n.ConfigurationUI.RefreshInfo(); local faction=seal(); assert(faction[1]~=zone[1])
    s.settings.Set("themeAuto",false); s.settings.Set("theme","neutral"); local fixed=t.serialize(seal()); s.map=2395; s.n.ConfigurationUI.RefreshInfo(); equal(t.serialize(seal()),fixed)
    s.n.ConfigurationUI.Close()
end)

test("opção de texto nova funciona sem alterar renderer e edição mantém foco e posição",function()
    local s=scene(); local n=s.n
    assert(n.Settings.Register("note",{type="string",default="",maxLength=40}))
    assert(n.ConfigurationCatalog.RegisterOption("general",{id="note",order=4,kind="text",title="Nota",field="note"}))
    s.open(); local edit=s.control("note","EditBox"); assert(edit); edit:SetFocus(); edit:SetText("Uma memória"); edit.cursor=7
    edit.scripts.OnTextChanged(edit,true); equal(s.root.note,"Uma memória"); equal(edit:HasFocus(),true); equal(edit.cursor,7)
    s.n.ConfigurationUI.Close()
end)

test("livro impede consumo concorrente das teclas pelo cinema e reativa ao fechar",function()
    local n=t.core(); local p=t.surfaces.platform(n); local open=true
    n.ConfigurationUI={IsOpen=function() return open end}; equal(p.api.KeyAllowed(),false)
    open=false; equal(p.api.KeyAllowed(),true)
end)

test("evento de fim de combate não insere captura e comandos usam mesma observação genérica",function()
    local c=t.client(); local ui=t.surfaces.wire(c); c.start(); c.fire("GOSSIP_SHOW"); c.flush()
    local before=t.serialize(c.saved()); c.fire("PLAYER_REGEN_ENABLED"); equal(t.serialize(c.saved()),before)
    c.command("dialogo"); equal(c.settings().dialogEnabled,false); equal(ui.visible,false)
    c.command("botao"); equal(c.settings().minimapHidden,true); equal(c.button.shown,false)
end)

test("ações registradas pelo próprio módulo funcionam sem mudar adaptador e recusam duplicatas",function()
    local s=scene(); local r=s.n.ConfigurationCatalog; local calls=0
    assert(r.RegisterAction("module.action",function() calls=calls+1; return true end))
    equal(r.RegisterAction("module.action",function() end),nil)
    equal(r.RegisterOption("general",{id="missingAction",order=4,kind="action",action="absent",title="Ausente"}),nil)
    assert(r.RegisterOption("general",{id="moduleAction",order=4,kind="action",action="module.action",title="Ação do módulo",button="Executar"}))
    s.open(); s.select("Executar"); equal(calls,1); equal(#s.records,0)
end)

test("limites de descritor tipos e campos interativos sem vínculo são rejeitados antes de registrar",function()
    local n=t.core(); local schema=n.Settings; local r=n.ConfigurationCatalog
    for _,spec in ipairs({{type="boolean",default=true,min=1},{type="string",default="",step=1},
        {type="number",default=1,maxLength=5},{type="number",default=1,min=2,max=1},
        {type="number",default=1,step=0},{type="string",default="x",values={{value="x",text="X"},{value="x",text="Outra"}}}}) do
        equal(schema.Register("bad",spec),nil); equal(schema.Describe("bad"),nil)
    end
    equal(r.RegisterOption("general",{id="bad",order=4,kind="switch",title="Sem campo",value=true}),nil)
    equal(r.RegisterOption("general",{id="bad",order=4,kind="switch",title="Tipo incorreto",field="dialogEnabled",protected="false"}),nil)
    assert(schema.Register("mustStay",{type="boolean",default=true,validate=function(value) return value end}))
    local settings=schema.Open(nil); equal(settings.Toggle("mustStay"),nil); equal(settings.Read("mustStay"),true)
end)

test("seleção numérica e informação estática podem ser acrescentadas por declaração",function()
    local s=scene(); local n=s.n
    assert(n.Settings.Register("interval",{type="number",default=1,values={{value=1,text="Uma vez"},{value=2,text="Duas vezes"}}}))
    assert(n.ConfigurationCatalog.RegisterOption("general",{id="interval",order=4,kind="select",title="Intervalo",field="interval"}))
    assert(n.ConfigurationCatalog.RegisterOption("general",{id="static",order=5,kind="info",title="Informação",value="Uma informação do módulo."}))
    assert(n.ConfigurationCatalog.RegisterOption("general",{id="readOnly",order=6,kind="info",title="Campo somente leitura",field="minimapHidden"}))
    s.open(); assert(s.region("Uma informação do módulo.")); assert(not s.control("interval","Button")) -- duas escolhas: seleção segmentada
    s.select("Duas vezes"); equal(s.root.interval,2); assert(s.region("false"))
end)

test("acesso real da composição aplica preferências e lê contadores sem alterar diário",function()
    local c=t.client(nil,{schemaVersion=1,minimapAngle=76,minimapHidden=false,dialogEnabled=true})
    local cinema=t.surfaces.wire(c); local callbacks,shown,snapshot,theme,confirm
    c.namespace.ConfigurationView.New=function(value)
        callbacks=value
        return {IsOpen=function() return shown==true end,Open=function() shown=true end,Hide=function() shown=false end,
            Render=function(input,newTheme) snapshot,theme=input,newTheme; return true end,
            Confirm=function(callback) confirm=callback end}
    end
    c.start(); c.fire("GOSSIP_SHOW"); c.flush(); local before=t.serialize(c.saved())
    c.command("config"); equal(shown,true)
    callbacks.Select("dialogue"); callbacks.Write("speed",100); equal(c.settings().speechSpeed,100); equal(cinema.view.speechSpeed,100)
    callbacks.Write("numbers",false); equal(cinema.view.numberHotkeys,false)
    callbacks.Select("themes"); callbacks.Write("theme","horde"); equal(theme.key,"horde"); equal(cinema.view.theme.key,"horde"); callbacks.Select("general")
    callbacks.Write("minimap",false); equal(c.button.shown,false)
    callbacks.Select("journal"); equal(snapshot.options[1].value,#c.saved().events); equal(snapshot.options[2].value,#c.saved().events)
    -- 0.19.0: Restaurar padrões aplica direto (sem confirmação).
    assert(callbacks.Reset()); equal(confirm,nil); equal(c.settings().theme,"nerdistorias"); equal(c.settings().themeAuto,false); equal(c.settings().minimapAngle,76)
    equal(t.serialize(c.saved()),before)
    callbacks.Action("sync"); equal(shown,false); equal(c.popupRequests,1); c.respond(false); equal(c.reloads,0)
    c.command("config"); equal(shown,true); c.fire("PLAYER_LEAVING_WORLD"); equal(shown,false)
end)

test("falha de textura do livro registra causa fecha teclado e não impede nova tentativa",function()
    local s=scene(); local color=s.r.env.CreateColor; s.r.env.CreateColor=function() error("book_texture_original") end
    equal(s.n.ConfigurationUI.Open(),false); equal(s.n.ConfigurationUI.IsOpen(),false)
    local record=s.records[#s.records]; equal(record.code,"configuration_error"); assert(record.message:find("book_texture_original",1,true)); assert(record.stack)
    equal(s.frame().keyboard,false)
    s.r.env.CreateColor=color; s.open(); equal(s.n.ConfigurationUI.IsOpen(),true)
end)

test("tamanho novo sem confirmação não inutiliza livro ao navegar capítulos",function()
    local s=scene(true); s.n.FontAPI.Preload(); s.r.advance(.2)
    local blocked=true
    s.r.rejectFont=function(path,size) return blocked and size~=21 and path:find("NerdWow\\Fonts\\",1,true)~=nil end
    s.open(); assert(s.region("Geral")); assert(not s.region(s.n.Text.configLoading))
    s.r.advance(5.2); s.select("Diálogo"); s.select("Sobre")
    assert(s.region("Sobre")); assert(s.control("github","EditBox")); equal(s.n.ConfigurationUI.IsOpen(),true)
    for _,record in ipairs(s.records) do equal(record.code,"font_fallback") end
    -- Uma reserva por face embutida recusada (cinco faces com a Medium).
    assert(#s.records>0 and #s.records<=5)
    blocked=false; s.select("Geral")
    assert(s.region("Geral").font:find("NerdWow\\Fonts\\",1,true))
    s.n.ConfigurationUI.Close(); s.open(); assert(s.region("Geral")); s.r.drain(); equal(#s.r.timers,0)
end)

test("botão direito reabre renderer real após verificação terminal sem reload",function()
    local c=t.client(); local s=scene(true); s.n.FontAPI.Preload(); s.r.advance(.2)
    local blocked=true
    s.r.rejectFont=function(path,size) return blocked and size==s.n.FontAPI.Scale().title and path:find("NerdWow\\Fonts\\",1,true)~=nil end
    c.namespace.ConfigurationUI.Open=s.n.ConfigurationUI.Open
    c.start()
    c.buttonEvent("OnMouseUp","RightButton",true); s.r.advance(5.2)
    local root=s.frame(); if root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end
    equal(s.n.ConfigurationUI.IsOpen(),true); assert(s.region("Geral"))
    s.n.ConfigurationUI.Close(); blocked=false
    c.buttonEvent("OnMouseUp","RightButton",true); root=s.frame(); if root.scripts.OnUpdate then root.scripts.OnUpdate(root,1) end
    equal(s.n.ConfigurationUI.IsOpen(),true); assert(s.region("Geral").font:find("NotoSans-Bold.ttf",1,true))
    equal(c.reloads,0); equal(c.popupRequests,0); s.r.drain(); equal(#s.r.timers,0)
end)

test("falha real de Render descarta view e próxima abertura cria livro limpo",function()
    local s=scene(); s.open(); local old=s.frame()
    s.r.getFont=function() error("book_region_original") end
    -- A chapter with a new EditBox forces verification on an actual region.
    s.select("Sobre"); equal(s.n.ConfigurationUI.IsOpen(),false)
    equal(old.keyboard,false); equal(old.shown,false)
    local last=s.records[#s.records]; equal(last.code,"configuration_error")
    assert(last.message:find("book_region_original",1,true)); assert(last.stack)
    s.r.getFont=nil; s.open(); assert(s.frame()~=old); assert(s.control("github","EditBox"))
    assert(not s.region(s.n.Text.configLoading)); equal(s.n.ConfigurationUI.IsOpen(),true)
end)

-- Alfa pintado num retângulo arredondado (faixa do meio).
local function fillAlpha(rect) return rect.s[2].gradient[2][4] end
test("índice botões e foco seguem a Tela 2 nos sete temas",function()
    for _,theme in ipairs({"nerdistorias","alliance","horde","quelthalas","neutral","druid","hunter"}) do
        local s=scene(); s.settings.Set("themeAuto",false); s.settings.Set("theme",theme); s.open()
        local chosen=s.button("Geral"); local nextChapter=s.button("Diálogo")
        -- .cw-nav button.on: degradê do selo .6 → .14 e filete; hover: branco a .05.
        equal(chosen.current,true); equal(nextChapter.current,false)
        assert(math.abs(fillAlpha(chosen.fill)-.6)<1e-6); equal(chosen.bar.shown,true); equal(nextChapter.fill.s[2].shown,false)
        nextChapter.scripts.OnEnter(nextChapter); assert(math.abs(fillAlpha(nextChapter.fill)-.05)<1e-6); equal(nextChapter.fill.s[2].shown,true)
        nextChapter.scripts.OnLeave(nextChapter); equal(nextChapter.fill.s[2].shown,false)
        -- .cw-btn: degradê branco .09 → preto .18; hover clareia; Concluir é o principal (selo).
        local reset=s.button("Restaurar padrões"); local before=reset.fill.s[2].gradient[3][4]
        reset.scripts.OnEnter(reset); assert(reset.fill.s[2].gradient[3][4]>before); reset.scripts.OnLeave(reset)
        local back=s.button("Concluir"); equal(back.primary,true); equal(back.glow.shown,true)
        assert(back.label.textColor[1]>.9 and back.label.textColor[2]>.9 and back.label.textColor[3]>.9)
        -- Tab percorre os controles da página; setas ajustam; o anel de foco segue o raio do controle.
        local root=s.frame(); local view=s.n.ConfigurationUI.View()
        root.scripts.OnKeyDown(root,"TAB"); local first=assert(view.Focused()); equal(first.parent.spec.id,"interfaceScale")
        root.scripts.OnKeyDown(root,"TAB"); equal(view.Focused().parent.spec.id,"textSize")
        root.scripts.OnKeyDown(root,"RIGHT"); equal(s.settings.Read("textSize"),105)
        equal(view.Parts().theme,theme); equal(view.Parts().window.glass,theme=="nerdistorias")
        s.n.ConfigurationUI.Close()
    end
end)

test("hover não habilita em breve e seleção sublinhada conserva destaque",function()
    -- Tema: seleção segmentada (Frame) quando cabe; lista suspensa (Button) como reserva.
    -- Tema: cartões (.tgrid) no capítulo Temas.
    local s=scene(); s.open(); s.select("Temas"); local choice=s.button("Neutro")
    choice.scripts.OnClick(choice); equal(s.root.theme,"neutral")
    local checked=0
    for _,chapter in ipairs({"Personagem","Personagem e alvo"}) do
        s.select(chapter)
        for _,frame in ipairs(s.r.frames) do
            local kind=frame.kind
            if frame.parent.spec and frame.parent.spec.soon and (kind=="Button" or kind=="Slider" or kind=="EditBox") and visible(frame) then
                if frame.scripts.OnEnter then frame.scripts.OnEnter(frame) end
                equal(frame.enabled,false); checked=checked+1
                if frame.scripts.OnClick then local before=t.serialize(s.root); frame.scripts.OnClick(frame); equal(t.serialize(s.root),before) end
            end
        end
    end
    assert(checked>=6,checked)
    s.n.ConfigurationUI.Close()
end)
test("Personagem e Sobre abrem com Noto Sans em EditBox estrita em proporções e escalas",function()
    for _,size in ipairs({{1920,1080},{3440,1440},{5120,1440},{6400/3,1200}}) do
        for _,scale in ipairs({.64,.8,1,1.25}) do
            local s=scene(); s.r.parent:SetSize(size[1]/scale,size[2]/scale)
            local before=t.serialize(s.root); s.open()
            for _,chapter in ipairs({"Personagem","Sobre","Personagem","Sobre"}) do
                s.select(chapter); equal(s.n.ConfigurationUI.IsOpen(),true)
                local ids=chapter=="Personagem" and {"name","title"} or {"github"}
                for _,id in ipairs(ids) do
                    local edit=assert(s.control(id,"EditBox"))
                    assert(edit.font:find("NotoSans-Regular.ttf",1,true)); equal(edit.flags,"")
                    equal(edit.enabled,chapter=="Sobre"); equal(edit.size,s.n.FontAPI.Scale().body)
                    assert(edit:GetText()~=""); assert(visible(edit))
                end
                assert(not s.region(s.n.Text.configLoading))
            end
            equal(#s.records,0); equal(t.serialize(s.root),before); s.n.ConfigurationUI.Close()
        end
    end
end)

test("GitHub recebe foco seleção e Ctrl C nativo sem aceitar edição nem fechar livro",function()
    local s=scene(); s.open(); s.select("Sobre")
    local edit=assert(s.control("github","EditBox")); local expected=edit:GetText(); local root=s.frame()
    equal(edit.enabled,true); edit:SetFocus(); equal(edit:HasFocus(),true); equal(edit.highlighted,true)
    root.scripts.OnKeyDown(root,"C"); equal(root.propagate,true); equal(s.r.focus,edit)
    equal(edit:GetText(),expected); assert(expected:find("https://github.com/ThiagoGregson/",1,true))
    edit:SetText("edição indevida"); edit.scripts.OnTextChanged(edit,true); equal(edit:GetText(),expected)
    equal(edit.highlighted,true); equal(s.n.ConfigurationUI.IsOpen(),true)
    s.select("Personagem")
    for _,id in ipairs({"name","title"}) do
        local future=s.control(id,"EditBox"); equal(future.enabled,false); equal(future.parent.spec.soon,true)
        future.scripts.OnTextChanged(future,true); equal(s.root[id],nil)
    end
    equal(#s.records,0); s.n.ConfigurationUI.Close()
end)

test("recusa de fonte embutida em EditBox usa Arial com flags válidas e capítulo aberto",function()
    local s=scene()
    s.r.rejectFont=function(path,_,_,object)
        return object.kind=="EditBox" and path:find("NerdWow\\Fonts\\",1,true)~=nil
    end
    s.open(); s.select("Personagem"); s.select("Sobre")
    local edit=s.control("github","EditBox")
    equal(edit.font,"Fonts\\ARIALN.TTF"); equal(edit.flags,""); equal(edit.enabled,true)
    equal(s.n.ConfigurationUI.IsOpen(),true); equal(#s.records,1); equal(s.records[1].code,"font_fallback")
    for _,call in ipairs(s.r.fontCalls) do equal(call.flags,"") end
    s.n.ConfigurationUI.Close()
end)

test("ambas fontes recusadas ou com erro conservam capítulos por objeto nativo e recuperam",function()
    for _,mode in ipairs({"false","error"}) do
        local s=scene(true); s.n.FontAPI.Preload(); s.r.advance(.2)
        local rejected=true
        s.r.rejectFont=function(_,_,_,object)
            if rejected and object.kind=="EditBox" then
                if mode=="error" then error("editbox_font_original") end
                return true
            end
        end
        s.open(); s.select("Personagem")
        for _,id in ipairs({"name","title"}) do
            local future=assert(s.control(id,"EditBox")); equal(future.fontObject,s.r.env.GameFontNormal)
            equal(future.enabled,false); assert(future.text~="")
        end
        s.select("Sobre"); local edit=assert(s.control("github","EditBox"))
        equal(edit.fontObject,s.r.env.GameFontNormal); equal(edit.enabled,true); edit:SetFocus(); equal(edit.highlighted,true)
        equal(#s.records,1); equal(s.records[1].code,"font_fallback_failed")
        assert(s.records[1].message:find("recovered=true",1,true))
        if mode=="error" then assert(s.records[1].message:find("editbox_font_original",1,true)); assert(s.records[1].stack) end
        equal(s.n.ConfigurationUI.IsOpen(),true); assert(not s.region(s.n.Text.configLoading))
        local text=edit:GetText(); rejected=false; s.r.advance(1.1)
        assert(edit.font:find("NotoSans-Regular.ttf",1,true)); equal(edit:GetText(),text); equal(edit:HasFocus(),true)
        s.select("Personagem"); assert(s.control("name","EditBox").font:find("NotoSans-Regular.ttf",1,true))
        s.n.ConfigurationUI.Close(); s.open(); s.select("Sobre"); equal(s.n.ConfigurationUI.IsOpen(),true)
        equal(#s.records,1); s.r.drain(); equal(#s.r.timers,0)
    end
end)
test("SetFont false em EditBox com identidade Noto Sans confirmada não usa fallback",function()
    local s=scene(true); s.n.FontAPI.Preload(); s.r.advance(.2)
    s.r.fontBehavior=function(path,_,flags,object)
        if object.kind=="EditBox" and path:find("NerdWow\\Fonts\\",1,true) then
            equal(flags,""); return {delay=.3,identityNow=true,factor=1}
        end
    end
    s.open(); s.select("Personagem")
    for _,id in ipairs({"name","title"}) do
        local field=assert(s.control(id,"EditBox")); assert(field.font:find("NotoSans-Regular.ttf",1,true))
        equal(field.enabled,false); equal(field.fontObject,nil)
    end
    s.select("Sobre"); local field=assert(s.control("github","EditBox"))
    assert(field.font:find("NotoSans-Regular.ttf",1,true)); equal(field.enabled,true)
    s.r.drain(); equal(#s.records,0); equal(s.n.ConfigurationUI.IsOpen(),true)
    s.n.ConfigurationUI.Close()
end)

local function fadeScene()
    local n=t.core()
    local settings,root=n.Settings.Open({schemaVersion=1,profiles={Antigo={values={actionRows="2"}}}})
    local profiles=n.Profiles.Open(root,settings)
    assert(profiles.Use("Antigo"))
    local s={settings=settings,profiles=profiles,events={},groups=0}
    local function object()
        local frame={alpha=1}
        function frame:GetAlpha() return self.alpha end
        function frame:SetAlpha(value) self.alpha=value end
        function frame:CreateAnimationGroup()
            assert(not s.combat)
            s.groups=s.groups+1
            local anim={}
            function anim:SetDuration(value) self.duration=value end
            function anim:SetFromAlpha(value) self.from=value end
            function anim:SetToAlpha(value) self.to=value end
            local group={}
            function group:SetToFinalAlpha(value) assert(value) end
            function group:CreateAnimation(kind) equal(kind,"Alpha"); return anim end
            function group:GetAnimations() return anim end
            function group:IsPlaying() return self.midway==true end
            function anim:GetSmoothProgress() return .5 end
            function group:Stop()
                if self.midway then frame.alpha=anim.from end
                self.midway=nil
                self.playing=false
            end
            function group:Halfway()
                self.midway=true
                frame.alpha=(anim.from+anim.to)/2
            end
            function group:Play()
                self.playing=true
                equal(anim.from,frame.alpha)
                frame.alpha=anim.to
                frame.duration=anim.duration
                s.plays=(s.plays or 0)+1
            end
            frame.group=group
            return group
        end
        return frame
    end
    s.art,s.bar,s.player,s.target=object(),object(),object(),object()
    local dock=object()
    function dock:GetFrameLevel() return 1 end
    s.sign=object()
    function s.bar:IsShown() return not self.hidden end
    local rows={{frame=s.bar}}
    s.row=rows[1]
    n.ActionBarsUI={Surface=function() return {root=dock,art=s.art,sign=s.sign,rows=rows} end}
    n.UnitFrame={list={{Surface=function() return {root=s.player} end},{Surface=function() return {root=s.target} end}}}
    local env={
        InCombatLockdown=function() return s.combat end,
        UnitExists=function() return s.hasTarget end,
        UnitInVehicle=function() return s.vehicle end,
        C_PetBattles={IsInBattle=function() return s.pets end},
        C_Timer={NewTimer=function(seconds,fn)
            local timer={seconds=seconds}
            function timer:Cancel() self.cancelled=true end
            function timer:fire() assert(not self.cancelled); fn() end
            s.timer=timer
            return timer
        end},
        CreateFrame=function(_,_,parent)
            if parent then
                local sensor={scripts={}}
                function sensor:SetAllPoints(target) equal(target,dock) end
                function sensor:SetFrameLevel(value) equal(value,1) end
                function sensor:SetMouseClickEnabled(value) equal(value,false) end
                function sensor:SetMouseMotionEnabled(value) self.motion=value end
                function sensor:SetScript(key,fn) self.scripts[key]=fn end
                s.sensor=sensor
                return sensor
            end
            return {RegisterEvent=function(_,name) s.events[name]=true end,
                UnregisterAllEvents=function() s.events={} end,
                SetScript=function(_,name,fn) equal(name,"OnEvent"); s.event=fn end}
        end}
    setmetatable(env,{__index=_G})
    t.loadModule("Integration/CenterFade.lua",n,env)
    s.fade=n.CenterFade
    s.fade.Initialize(settings)
    function s.fire(event)
        assert(s.events[event])
        -- Na entrada o evento precede o bloqueio, na saída o bloqueio já caiu.
        if event=="PLAYER_REGEN_ENABLED" then s.combat=false end
        s.event(nil,event,"player")
        if event=="PLAYER_REGEN_DISABLED" then s.combat=true end
    end
    function s.check(art,bar,unit)
        equal(s.art.alpha,art); equal(s.bar.alpha,bar)
        equal(s.player.alpha,unit); equal(s.target.alpha,unit); equal(dock.alpha,1)
    end
    return s
end

test("esmaecer: linha fixa nos três alcances e retorno ao perfil",function()
    local s=fadeScene()
    local row=s.row
    row.fixed=true
    for _,scope in ipairs({"all","bars","art"}) do
        s.fade.Preview(scope)
        equal(s.bar.alpha,1)
        equal(s.art.alpha,scope=="bars" and 1 or .25)
        equal(s.sign.alpha,1,"o número da página acompanha a linha fixa")
        s.fade.Preview(nil)
    end
    row.fixed=false
    s.fade.Preview("all")
    equal(s.bar.alpha,.25)
    s.fade.Preview(nil)
end)

test("esmaecer: interrupção com Stop que repõe o alfa inicial",function()
    local s=fadeScene()
    s.hasTarget=true
    assert(s.settings.Apply({fade=true,fadeDelay=0}))
    s.bar.group:Halfway()
    equal(s.bar.alpha,.625)
    s.art.group:Halfway()
    s.art.alpha=1
    s.fire("PLAYER_REGEN_DISABLED")
    equal(s.bar.group:GetAnimations().from,.625)
    equal(s.bar.group:GetAnimations().to,1)
    equal(s.art.group:GetAnimations().from,.625)
    s.check(1,1,1)
end)

test("esmaecer: entrada antes do bloqueio devolve o bloco sem esperar outro evento",function()
    for _,hasTarget in ipairs({true,false}) do
        local s=fadeScene()
        s.hasTarget=hasTarget
        assert(s.settings.Apply({fade=true,fadeJoin="all",fadeTarget=not hasTarget}))
        s.fire("PLAYER_REGEN_DISABLED")
        assert(s.timer.cancelled)
        s.check(1,1,1)
        s.fire("PLAYER_REGEN_ENABLED")
        s.timer:fire()
        s.check(.25,.25,.25)
        assert(not s.combat)
        s.fire("PLAYER_REGEN_DISABLED")
        s.check(1,1,1)
        assert(s.combat)
        s.fire("PLAYER_TARGET_CHANGED")
        s.check(1,1,1)
        s.fire("PLAYER_REGEN_ENABLED")
        s.timer:fire()
        s.check(.25,.25,.25)
    end
end)

test("esmaecer: perfil antigo, condições, espera cancelada, mouse e animação",function()
    local s=fadeScene()
    local h=s.settings
    equal(h.Read("fade"),false); equal(h.Read("fadeAlpha"),25)
    equal(h.Read("fadeTime"),400); equal(h.Read("fadeDelay"),1.5)
    equal(h.Read("fadeJoin"),"any"); equal(h.Read("fadeWhat"),"all")
    assert(h.Read("fadeCombat") and h.Read("fadeTarget") and h.Read("fadeHover"))
    assert(not next(s.events) and s.groups==0 and not s.timer)
    s.hasTarget=true
    assert(h.Set("fade",true))
    equal(s.timer.seconds,1.5)
    s.fire("PLAYER_REGEN_DISABLED")
    assert(s.timer.cancelled); s.check(1,1,1)
    s.fire("PLAYER_REGEN_ENABLED")
    s.timer:fire(); s.check(.25,.25,.25); equal(s.bar.duration,.4)
    assert(s.sensor.motion); s.sensor.scripts.OnEnter(); s.check(1,1,1); equal(s.bar.duration,.4)
    s.sensor.scripts.OnLeave(); s.timer:fire(); s.check(.25,.25,.25)
    s.fire("PLAYER_REGEN_DISABLED"); s.check(1,1,1)
    s.hasTarget=false; s.fire("PLAYER_TARGET_CHANGED"); s.timer:fire(); s.check(.25,.25,.25)
    assert(h.Set("fadeJoin","all")); s.check(1,1,1)
    s.fire("PLAYER_REGEN_ENABLED"); s.timer:fire(); s.check(.25,.25,.25)
    s.hasTarget=true; s.fire("PLAYER_TARGET_CHANGED"); s.check(1,1,1)
    assert(h.Apply({fadeCombat=false,fadeTarget=false})); s.check(1,1,1)
    assert(h.Apply({fadeTarget=true,fadeHover=false,reduceMotion=true}))
    local plays=s.plays
    s.hasTarget=false; s.fire("PLAYER_TARGET_CHANGED"); s.check(.25,.25,.25)
    s.fade.Hover(true); s.check(.25,.25,.25)
    s.hasTarget=true; s.fire("PLAYER_TARGET_CHANGED"); s.check(1,1,1)
    equal(s.plays,plays)
    assert(s.profiles.Shared()); assert(not next(s.events))
    assert(s.profiles.Use("Antigo")); assert(h.Read("fade") and next(s.events))
    assert(h.Set("fade",false)); assert(not next(s.events) and not s.sensor.motion); s.check(1,1,1)
end)

test("esmaecer: alcances, limites, cinema, edição, veículo, mascotes e autoteste",function()
    local s=fadeScene()
    local h=s.settings
    assert(h.Apply({fade=true,fadeDelay=0,fadeTime=0,fadeAlpha=0}))
    s.check(0,0,0)
    assert(h.Apply({fadeWhat="bars",fadeAlpha=90})); s.check(1,.9,1)
    assert(h.Set("fadeWhat","art")); s.check(.9,1,1)
    assert(h.Apply({fadeDelay=5,fadeTime=1500,fadeWhat="all"}))
    equal(s.timer.seconds,5); s.timer:fire(); equal(s.bar.duration,1.5)
    s.fade.Suspend("cinema",true); s.check(1,1,1); assert(not next(s.events))
    s.player:SetAlpha(.3)
    s.fade.Suspend("edit",true); s.fade.Suspend("cinema",false)
    equal(s.player.alpha,.3)
    s.player:SetAlpha(1); s.fade.Suspend("edit",false)
    s.timer:fire(); s.check(.9,.9,.9)
    s.vehicle=true; s.fire("UNIT_ENTERED_VEHICLE"); s.check(1,1,1)
    s.vehicle=false; s.fire("UNIT_EXITED_VEHICLE"); s.timer:fire()
    s.pets=true; s.fire("PET_BATTLE_OPENING_START"); s.check(1,1,1)
    s.pets=false; s.fire("PET_BATTLE_CLOSE"); s.timer:fire()
    s.fade.Suspend("test",true)
    s.fade.Preview("all"); s.check(.25,.25,.25)
    s.fade.Preview("bars"); s.check(1,.25,1)
    s.fade.Preview("art"); s.check(.25,1,1)
    s.fade.Preview(nil); s.check(1,1,1)
    s.fade.Suspend("test",false); s.timer:fire(); s.check(.9,.9,.9)
    assert(h.Set("fade",false)); s.check(1,1,1)
    for _,object in ipairs({s.art,s.bar,s.player,s.target}) do assert(not object.group.playing) end
end)
return {scene=scene,visible=visible}
