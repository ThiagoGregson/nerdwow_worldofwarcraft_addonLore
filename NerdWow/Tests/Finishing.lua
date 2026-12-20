-- Etapa 2.8: barra pelo conteúdo, brasões verificados, origem do interlocutor,
-- oferta sem ID, objetivo repetido e combate. Executado pelo harness; fora do TOC.
local t=...
local test,equal,core,client=t.test,t.equal,t.core,t.client
local renderer,platform=t.surfaces.renderer,t.surfaces.platform
local NPC={name="Arquivista Velann",faction="Horde",creatureID=777}
local function gossip(text,options)
    return {moment="GOSSIP",text=text,npc=NPC,location={mapID=84,zone="Ventobravo",subZone=""},options=options}
end
-- Rótulos de medição (100000 px, alpha zero) não são texto visível.
local function visible(region) return region.width~=100000 and region.shown~=false end
local function find(r,text)
    for _,region in ipairs(r.regions) do if region.text==text and visible(region) then return region end end
end
local function count(r,text)
    local total=0
    for _,region in ipairs(r.regions) do if region.text==text and visible(region) then total=total+1 end end
    return total
end
local function button(r,text)
    for _,region in ipairs(r.regions) do
        if region.text==text and region.parent.kind=="Button" then return region.parent end
    end
end
local function textured(r,asset)
    for _,region in ipairs(r.regions) do if region.kind=="Texture" and region.texture==asset then return region end end
end
local function entries(c,code)
    local result={}
    for _,entry in ipairs((c.diagnostics() or {entries={}}).entries) do
        if entry.code==code then result[#result+1]=entry end
    end
    return result
end
local function events(c,kind)
    local result={}
    for _,event in ipairs(c.saved().events) do if event.type==kind then result[#result+1]=event end end
    return result
end

-- 1. Barra inferior ------------------------------------------------------------

test("fala curta ocupa só o conteúdo e a troca de fala interpola a barra sem salto",function()
    local n=core(); local r=renderer(n)
    local view=n.ConversationView.New({Error=function(fault) error(fault) end})
    equal(view.Show(assert(n.Conversation.Build(gossip("Saudações.")))),true)
    local root,bottom=r.frames[1],r.regions[2]
    root.scripts.OnUpdate(root,1)
    local short=bottom.height
    assert(short>=720*.12 and short<720*.27,"fala curta ainda usa barra fixa: "..short)
    view.Transition()
    equal(view.Show(assert(n.Conversation.Build(gossip(string.rep("Uma história longa demais. ",120))))),true)
    equal(bottom.height,short) -- começa da altura exibida, sem saltar
    local name=find(r,NPC.name); equal(name.alpha,0)
    root.scripts.OnUpdate(root,.1)
    assert(bottom.height>short and bottom.height<720*.38,"barra deveria estar no meio da transição")
    assert(name.alpha>0 and name.alpha<1)
    root.scripts.OnUpdate(root,1)
    equal(bottom.height,720*.38); equal(name.alpha,1)
    view.Complete(); root.scripts.OnUpdate(root,.1); equal(root.scripts.OnUpdate,nil)
end)

test("barra respeita piso e teto em 16:9 e ultralarga com texto de 80 a 140 por cento",function()
    for _,size in ipairs({{1920,1080},{3440,1440}}) do
        for _,percent in ipairs({80,100,140}) do
            local n=core(); local r=renderer(n); r.parent:SetSize(size[1],size[2])
            local view=n.ConversationView.New({Error=function(fault) error(fault) end})
            local prepared=assert(n.Conversation.Build(gossip("Saudações.",{{index=1,optionID=1,text="Até logo."}})))
            n.Conversation.Configure(prepared,{textSize=percent})
            equal(view.Show(prepared),true)
            local root,bottom=r.frames[1],r.regions[2]; root.scripts.OnUpdate(root,1)
            assert(bottom.height>=size[2]*.12 and bottom.height<size[2]*.27,size[1].."x"..percent..": "..bottom.height)
            local name=find(r,NPC.name); assert(name.points[1][5]<=bottom.height,"cabeçalho fora da barra")
        end
    end
end)

-- 2. Brasões -------------------------------------------------------------------

test("seis temas declaram os brasões nativos confirmados na 12.1.7, o Nerdistórias a arte própria, e reservas definidas",function()
    local n=core(); local themes=n.DialogueThemes
    local expected={quelthalas=255126,alliance=516949,horde=516953,neutral=616345,druid=1389453,hunter=1389454}
    for key,crest in pairs(expected) do equal(themes.Resolve(nil,nil,key).crest,crest) end
    -- 0.21.0: o brasão largo do Nerdistórias vem do gerador oficial (Art/crestNerdistorias, recorte v do desenho).
    local own=themes.Resolve(nil,nil,"nerdistorias"); equal(own.crest,n.BookArt.crestNerdistorias.path)
    equal(own.crestCoords[4],n.BookArt.crestNerdistorias.v)
    equal(#themes.Crests(),7)
    for _,entry in ipairs(themes.Crests()) do assert(entry.crest~=nil and entry.crest~="",entry.key) end
    equal(themes.CREST_RESERVES[1],132487); equal(themes.CREST_RESERVES[2],134400)
end)

-- 0.55.1 (regra "Usabilidade e texto"): contraste WCAG mínimo de 4,5:1 para o texto de exemplo dos campos (sobre o fundo
-- do campo) e para o texto secundário (sobre a superfície da janela), em todos os temas.
test("contraste: texto de exemplo e texto secundário com pelo menos 4,5:1 em todos os temas",function()
    local n=core(); local T=n.DialogueThemes
    assert(math.abs(T.Contrast("ffffff","000000")-21)<.01)
    equal(T.Readable("ffffff","000000"),"ffffff")
    equal(T.Effective("ffffff",0,"000000"),"000000"); equal(T.Effective("ffffff",1,"000000"),"ffffff")
    -- O Nerdistórias (aprovado) não muda de tinta.
    equal(T.Resolve(nil,nil,"nerdistorias").inkSoft,"c5b9d2")
    for _,key in ipairs(T.ORDER) do
        local t=T.Resolve(nil,nil,key)
        assert(T.Contrast(T.HintInk(t),T.FieldBackground(t))>=T.CONTRAST_MIN,key..": texto de exemplo")
        assert(T.Contrast(t.inkSoft,T.Surface(t))>=T.CONTRAST_MIN,key..": texto secundário")
        for _,role in ipairs({"inkHeader","inkClose","inkCloseHover"}) do
            assert(T.Contrast(t[role],T.HeaderBackground(t))>=T.CONTRAST_MIN,key..": "..role)
        end
        for _,role in ipairs({"inkGroup","inkNavGroup"}) do
            assert(T.Contrast(t[role],T.Surface(t))>=T.CONTRAST_MIN,key..": "..role)
        end
        assert(T.Contrast(t.inkBadge,t.badgeBg)>=T.CONTRAST_MIN,key..": contador")
    end
    -- O texto de exemplo a 60% de opacidade, como na 0.55.0, fica abaixo do mínimo: a medida considera a opacidade.
    local t=T.Resolve(nil,nil,"nerdistorias"); local bg=T.FieldBackground(t)
    assert(T.Contrast(T.Effective(t.inkSoft,.6,bg),bg)<T.CONTRAST_MIN)
end)

test("brasão ausente usa a reserva verificada e nunca deixa o selo vazio",function()
    local n=core(); local r=renderer(n); local recorded={}
    n.DiagnosticAPI.Bind(function(entry) recorded[#recorded+1]=entry end)
    r.missingTextures={[516953]=true}
    local view=n.ConversationView.New({Error=function(fault) error(fault) end})
    equal(view.Show(assert(n.Conversation.Build(gossip("Saudações.")))),true)
    assert(textured(r,132487),"reserva não aplicada"); equal(textured(r,516953),nil)
    equal(#recorded,1); equal(recorded[1].code,"theme_crest_missing"); equal(recorded[1].context.field,"crest.horde")
    view.Transition(); view.Show(assert(n.Conversation.Build(gossip("De novo."))))
    equal(#recorded,1) -- uma vez por tema na sessão
    n=core(); r=renderer(n); r.missingTextures={[616345]=true,[132487]=true,[134400]=true}
    view=n.ConversationView.New({Error=function(fault) error(fault) end})
    local neutral=gossip("Saudações."); neutral.npc={name="Viajante"}
    equal(view.Show(assert(n.Conversation.Build(neutral))),true)
    -- Sem nenhum arquivo confirmado, a última reserva definida ainda é aplicada.
    local calls={}
    local fake={SetTexture=function(_,asset) calls[#calls+1]=asset; return false end,SetTexCoord=function() end}
    equal(n.ThemeArt.Apply({fake},n.DialogueThemes.Resolve(nil,nil,"neutral")),134400)
    equal(calls[#calls],134400)
end)

test("verificação de carregamento confere os brasões de todos os temas uma vez",function()
    local c=client(); c.missingTextures={[516949]=true}
    c.start()
    local missing=entries(c,"theme_crest_missing")
    equal(#missing,1); equal(missing[1].context.field,"crest.alliance")
    equal(#entries(c,"theme_crest_check_failed"),0)
    c.missingTextures=nil
    local clean=client(); clean.start(); equal(#entries(clean,"theme_crest_missing"),0)
end)

-- 0.22.0: o brasão do Nerdistórias é arquivo solto do addon. O cliente não o tem no índice CASC: GetFileIDFromPath
-- devolve nil antes do primeiro uso e um ID local negativo depois. A 0.21.0 exigia ID positivo e recusava o
-- arquivo em toda entrada (no Retail, entrando direto no Núcleo Derretido), guardando a recusa até o /reload.
local function crestTexture()
    local t={}
    function t:SetTexture(asset) self.asset=asset; return true end
    function t:SetTexCoord() end
    return t
end
test("brasão do addon sem ID no índice é aceito ao entrar no jogo dentro de uma raide",function()
    local c=client(); c.instance="raid"
    local path=c.namespace.DialogueThemes.Resolve(nil,nil,"nerdistorias").crest
    equal(c.env.GetFileIDFromPath(path),nil) -- antes do primeiro uso, como no cliente
    c.start()
    equal(#entries(c,"theme_crest_missing"),0)
    assert(c.env.GetFileIDFromPath(path)<0,"o arquivo carregado recebe ID local negativo")
    local t=crestTexture()
    equal(c.namespace.ThemeArt.Apply({t},c.namespace.DialogueThemes.Resolve(nil,nil,"nerdistorias")),path)
    equal(t.asset,path)
end)

test("recusa passageira na tela de carregamento não vira aviso nem fica guardada",function()
    local c=client(); c.instance="raid"
    local path=c.namespace.DialogueThemes.Resolve(nil,nil,"nerdistorias").crest
    c.loadingTextures={[path]=true}
    c.start() -- start limpa a recusa antes do PLAYER_ENTERING_WORLD
    equal(#entries(c,"theme_crest_missing"),0)
    local t=crestTexture()
    equal(c.namespace.ThemeArt.Apply({t},c.namespace.DialogueThemes.Resolve(nil,nil,"nerdistorias")),path)
end)

test("brasão do addon realmente ausente é registrado depois do carregamento e volta sem /reload",function()
    local c=client(); c.instance="raid"
    local themes=c.namespace.DialogueThemes
    local path=themes.Resolve(nil,nil,"nerdistorias").crest
    c.missingTextures={[path]=true}
    c.fire("ADDON_LOADED","NerdWow")
    equal(#entries(c,"theme_crest_missing"),0) -- ainda pendente: a tela de carregamento não terminou
    c.fire("PLAYER_ENTERING_WORLD",true,false)
    local missing=entries(c,"theme_crest_missing")
    equal(#missing,1); equal(missing[1].context.field,"crest.nerdistorias")
    local fake={SetTexture=function(self,asset) self.asset=asset; return not (c.missingTextures and c.missingTextures[asset]) end,
        SetTexCoord=function() end}
    equal(c.namespace.ThemeArt.Apply({fake},themes.Resolve(nil,nil,"nerdistorias")),132487)
    -- O arquivo passou a carregar: a próxima aplicação usa o brasão próprio, sem /reload e sem novo aviso.
    c.missingTextures=nil
    equal(c.namespace.ThemeArt.Apply({fake},themes.Resolve(nil,nil,"nerdistorias")),path)
    equal(#entries(c,"theme_crest_missing"),1)
    -- O sentinela não confunde o aviso de interface com a captura em instância.
    local cases=(c.env.NerdWow_SelfTest or {}).sentinel
    equal(cases and cases.cases.secret_capture and cases.cases.secret_capture.lastFailure,nil)
end)

-- 3. Quem fala -----------------------------------------------------------------

test("cartaz ou objeto registra nome e origem sem exigir unidade existente",function()
    local c=client(); c.start()
    c.npc={guid="GameObject-0-3207-0-37-12345-0000ABCDEF",name="Cartaz de Procura-se"}
    c.env.UnitExists=function() return false end
    c.fire("QUEST_DETAIL")
    local offer=events(c,"QUEST_OFFERED")[1]
    equal(offer.payload.npc.name,"Cartaz de Procura-se"); equal(offer.payload.npc.source,"object")
    equal(offer.payload.npc.creatureID,nil); equal(offer.payload.npc.title,nil)
end)

test("missão de item apresenta o personagem com ou sem unidade e criatura segue como npc",function()
    local c=client(); c.start()
    c.npc={guid=t.A,name="Exemplo",faction="Alliance"}
    c.fire("QUEST_DETAIL")
    local npc=events(c,"QUEST_OFFERED")[1].payload.npc
    equal(npc.source,"item"); equal(npc.name,"Exemplo"); equal(npc.faction,"Alliance")
    local other=client(); other.start(); other.npc=nil
    other.fire("QUEST_DETAIL",1307)
    npc=events(other,"QUEST_OFFERED")[1].payload.npc
    equal(npc.source,"item"); equal(npc.name,"Exemplo"); equal(npc.faction,"Alliance")
    local creature=client(); creature.start(); creature.fire("QUEST_DETAIL")
    npc=events(creature,"QUEST_OFFERED")[1].payload.npc
    equal(npc.source,"npc"); equal(npc.creatureID,777)
end)

test("origem é opcional e fechada no contrato do diário sem invalidar históricos",function()
    local n=core()
    local base={moment="OFFER",quest={id=9,title="Cartaz"},npc={name="Cartaz"}}
    assert(n.Schema.ValidateInput("QUEST_OFFERED",t.A,1795000000,base))
    base.npc.source="object"; equal(n.Schema.ValidateInput("QUEST_OFFERED",t.A,1795000000,base).npc.source,"object")
    base.npc.source="chefe"
    local snapshot,code,field=n.Schema.ValidateInput("QUEST_OFFERED",t.A,1795000000,base)
    equal(snapshot,nil); equal(code,"invalid_input"); equal(field,"payload.npc.source")
    local view={moment="GOSSIP",text="Olá.",npc={name="Livro antigo",source="object"}}
    equal(n.Schema.ValidateInput("GOSSIP_VIEWED",t.A,1795000000,view).npc.source,"object")
end)

test("legenda e assinatura usam o nome do objeto e só o caso vazio mostra interlocutor sem nome",function()
    local scene=t.parchment.scene("OFFER")
    scene.source.npc={name="Cartaz de Procura-se",source="object"}
    scene.c.Refresh()
    local r=scene.r
    equal(count(r,"Cartaz de Procura-se"),2) -- legenda e assinatura
    equal(count(r,scene.n.Text.cinemaUnknownNPC),0)
    scene.c.Close()
    scene=t.parchment.scene("OFFER"); scene.source.npc=nil; scene.c.Refresh()
    equal(count(scene.r,scene.n.Text.cinemaUnknownNPC),1)
end)

-- 4. Oferta sem ID -------------------------------------------------------------

test("oferta sem ID tenta de novo e segue normal quando o ID aparece",function()
    local c=client(); c.start(); local before=#c.messages
    c.quest.id=0; c.fire("QUEST_DETAIL")
    equal(#events(c,"QUEST_OFFERED"),0)
    c.quest.id=101; c.flush()
    equal(#events(c,"QUEST_OFFERED"),1); equal(events(c,"QUEST_OFFERED")[1].payload.quest.id,101)
    equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),0); equal(#entries(c,"api_unavailable"),0)
    equal(#c.messages,before)
end)

test("item na bolsa fornece o ID quando GetQuestID ainda vem vazio",function()
    local c=client(); c.start()
    c.quest.id=0; c.npc=nil
    c.env.C_Container={GetContainerNumSlots=function(bag) return bag==1 and 3 or 0 end,
        GetContainerItemID=function(bag,slot) return bag==1 and slot==3 and 1307 or nil end,
        GetContainerItemQuestInfo=function(bag,slot) equal(bag,1); equal(slot,3); return {questID=123,isActive=false} end}
    c.fire("QUEST_DETAIL",1307)
    local offer=events(c,"QUEST_OFFERED")[1]
    equal(offer.payload.quest.id,123); equal(offer.payload.npc.source,"item")
end)

test("sem ID após três tentativas grava oferta degradada com texto e um diagnóstico só",function()
    local c=client(); c.start(); local before=#c.messages
    c.quest.id=0; c.npc=nil; c.fire("QUEST_DETAIL",1307)
    for _=1,2 do c.flush() end
    equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),0) -- ainda dentro das três tentativas
    c.flush()
    local saved=events(c,"QUEST_OFFER_UNIDENTIFIED")
    equal(#saved,1)
    local payload=saved[1].payload
    equal(payload.moment,"OFFER"); equal(payload.quest.id,nil); equal(payload.startItemID,1307)
    equal(payload.quest.description,"Recupere a história."); equal(payload.quest.objectiveText,"Traga três tomos.")
    equal(payload.npc.source,"item"); equal(#events(c,"QUEST_OFFERED"),0)
    equal(#entries(c,"quest_id_unavailable"),1); equal(#entries(c,"api_unavailable"),0)
    equal(#c.messages,before) -- sem aviso de falha no chat
    c.fire("QUEST_DETAIL",1307); for _=1,3 do c.flush() end
    equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),1) -- mesmo texto: duplicado
    c.quest.description="Outra lore sem ID."; c.fire("QUEST_DETAIL"); c.fire("QUEST_FINISHED")
    equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),2); c.flush(); equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),2)
    equal(#entries(c,"quest_id_unavailable"),1)
end)

test("nova QUEST_DETAIL identificada com o mesmo texto substitui a pendência",function()
    local c=client(); c.start()
    c.quest.id=0; c.fire("QUEST_DETAIL")
    c.quest.id=101; c.fire("QUEST_DETAIL"); c.flush()
    equal(#events(c,"QUEST_OFFER_UNIDENTIFIED"),0); equal(#events(c,"QUEST_OFFERED"),1)
end)

test("tipo sem ID exige texto recusa campos por ID e preserva leitura do esquema",function()
    local n=core(); local Q=n.QuestDialogue
    equal(Q.ValidateUnidentified({moment="OFFER",quest={title="  "}}),nil)
    for _,input in ipairs({{moment="OFFER",quest={id=1,title="X"}},{moment="OFFER",quest={title="X"},objectives={}},
        {moment="OFFER",quest={title="X",rewardText="Y"}},{moment="PROGRESS",quest={title="X"}}}) do
        equal(Q.ValidateUnidentified(input),nil)
    end
    local root={schemaVersion=1,nextSequence=2,droppedEvents=0,events={{id=t.A..":1",sequence=1,timestamp=1795000000,
        type="QUEST_OFFER_UNIDENTIFIED",characterKey=t.A,payload={moment="OFFER",quest={description="Lore."},extra=true}}}}
    local journal=assert(n.Journal.Open(root)); equal(root.events[1].payload.extra,true)
    equal(journal.Append("QUEST_OFFER_UNIDENTIFIED",t.A,1795000001,{moment="OFFER",quest={description="Lore."},
        location={mapID=1,zone="Outro",subZone=""}}),nil)
    local broken={schemaVersion=1,nextSequence=2,droppedEvents=0,events={{id=t.A..":1",sequence=1,timestamp=1795000000,
        type="QUEST_OFFER_UNIDENTIFIED",characterKey=t.A,payload={moment="OFFER",quest={id=5,description="Lore."}}}}}
    equal(n.Journal.Open(broken),nil)
end)

-- 5. Objetivo repetido ---------------------------------------------------------

test("objetivo igual ao item da lista aparece uma vez e parecido continua visível",function()
    local n=core(); local P=n.QuestPresentation
    local objectives={{index=1,text="Fale com o Delegado Pedrosa."}}
    equal(P.ObjectiveText("Fale com o Delegado Pedrosa.",objectives),nil)
    equal(P.ObjectiveText("  |cffffd100Fale com o  Delegado\nPedrosa.|r ",objectives),nil)
    equal(P.ObjectiveText("Fale com o Delegado Pedrosa",objectives),"Fale com o Delegado Pedrosa")
    equal(P.ObjectiveText("Fale com o Delegado Pedroso.",objectives),"Fale com o Delegado Pedroso.")
    local scene=t.parchment.scene("OFFER")
    scene.source.quest.objectiveText=scene.source.objectives[2].text
    scene.c.Refresh()
    equal(count(scene.r,scene.source.objectives[2].text),1)
    assert(find(scene.r,scene.source.objectives[1].text))
end)

-- 6. Combate -------------------------------------------------------------------

local function combatScene()
    local n=core(); local r=renderer(n); local p=platform(n); local s={n=n,r=r,p=p,reports=0,enters=0,suspends=0}
    s.source=gossip("Saudações.",{{index=1,optionID=7001,orderIndex=0,text="Conte-me sua história."}})
    s.c=n.ConversationController.New({GetModel=function() return s.source end,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() s.reports=s.reports+1 end,
        Effects={Enter=function() s.enters=s.enters+1 end,Leave=function() end,Suspend=function() s.suspends=s.suspends+1 end}})
    s.c.Refresh(); s.root=r.frames[1]
    -- Simula a restrição do cliente: setters de teclado em combate são bloqueados.
    for _,method in ipairs({"SetPropagateKeyboardInput","EnableKeyboard"}) do
        local original=s.root[method]
        s.root[method]=function(self,value) assert(not p.combat,method.." chamado em combate"); return original(self,value) end
    end
    return s
end

test("combate durante a cena mantém janela pelo mouse sem setters de teclado e Esc segue ao jogo",function()
    local s=combatScene(); local root,p=s.root,s.p
    equal(root.shown,true); equal(s.enters,1)
    s.c.Handle("PLAYER_REGEN_DISABLED"); p.combat=true
    equal(s.suspends,1); equal(root.propagate,true); equal(root.shown,true)
    equal(find(s.r,s.n.Text.cinemaHintCombat).text,s.n.Text.cinemaHintCombat)
    root.scripts.OnKeyDown(root,"1"); root.scripts.OnKeyUp(root,"1"); equal(p.action,nil)
    root.scripts.OnKeyDown(root,"SPACE"); root.scripts.OnKeyDown(root,"ESCAPE")
    equal(p.action,nil); equal(root.shown,true); equal(root.propagate,true)
    local option=button(s.r,"Conte-me sua história.")
    option.scripts.OnClick(option); equal(p.action,"SelectOption"); equal(p.value,7001)
    s.source=nil; s.c.Handle("GOSSIP_CLOSED")
    for _,callback in ipairs(p.deadlines) do callback() end
    equal(root.shown,false); equal(p.root.alpha,.75); equal(s.reports,0)
    equal(p.child.keyboard,false); equal(p.api.HasPending(),true) -- teclado nativo aguarda o fim do bloqueio
    p.combat=false; s.c.Handle("PLAYER_REGEN_ENABLED")
    equal(p.child.keyboard,true); equal(p.api.HasPending(),false); equal(s.enters,1); equal(root.shown,false)
end)

test("fim do combate devolve atalhos e dica sem reabrir efeitos",function()
    local s=combatScene(); local root,p=s.root,s.p
    s.c.Handle("PLAYER_REGEN_DISABLED"); p.combat=true
    p.combat=false; s.c.Handle("PLAYER_REGEN_ENABLED")
    equal(s.enters,1); equal(root.shown,true)
    equal(count(s.r,s.n.Text.cinemaHintCombat),0)
    root.scripts.OnKeyDown(root,"1"); equal(p.action,"SelectOption"); equal(root.propagate,false)
end)

test("abertura em combate permanece nativa e recusa por teclado nativo é silenciosa",function()
    local n=core(); local r=renderer(n); local p=platform(n); local reports=0
    p.combat=true
    local c=n.ConversationController.New({GetModel=function() return gossip("Olá.") end,IsEnabled=function() return true end,
        View=n.ConversationView,Platform=p.api,Report=function() reports=reports+1 end})
    c.Refresh(); equal(#r.frames==0 or r.frames[1].shown==false,true); equal(p.root.alpha,.75); equal(reports,0)
    p.env.QuestFrame.keyboard=true
    local before=#p.env.QuestFrame.alphaHistory
    local ok,fault=pcall(p.api.TakeNative,"OFFER",function() end,true)
    equal(ok,false); assert(tostring(fault):find("combat_interface",1,true))
    equal(#p.env.QuestFrame.alphaHistory,before)
    c.Fail("TakeNative: combat_interface","native_show"); equal(reports,0)
end)
