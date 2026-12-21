local t=...
local equal=t.equal
local function scene(w,h)
    local s=t.configuration.mountScene(w or 1280,h or 720)
    local e=s.r.env
    t.loadModule("Integration/QuestRegister.lua",s.n,e)
    t.loadModule("Integration/QuestStories.lua",s.n,e)
    t.loadModule("Integration/QuestWindow.lua",s.n,e)
    local U=s.n.QuestWindow
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    U.UseFixture(s.n.QuestRegister.Fixture())
    return s,U,s.n.QuestRegister,e
end
t.configuration.questScene=scene
-- Exemplo no formato gravado (recompensa em dinheiro e experiência, sem o texto pronto do fixture): é o caminho real
-- da primeira abertura no jogo.
local function moneyFixture(Q)
    local rows=Q.Fixture()
    for _,v in ipairs(rows) do v.reward=nil; v.money=132000; v.xp=25000; v.rewards={} end
    return rows
end

-- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): o tamanho físico do texto é o do papel da escala (Typography.lua, pixels
-- físicos + Tamanho do texto), com escala efetiva baixa ou alta; antes era uma fração da altura da janela.
t.test("registro: tamanho físico da fonte segue a escala única com escala baixa e alta",function()
    for _,scale in ipairs({.5,1.15}) do
        local s,U=scene(3440,1440)
        s.r.simulateEffectiveScale=scale
        U.UseFixture(s.n.SelfTestFixtures.AccountQuests())
        assert(U.Toggle(true))
        local v=U.Surface()
        local win=s.n.Window.Isolate(v.frame)
        local typography=s.n.FontAPI.Scale(s.settings.Read("textSize"))
        -- A janela só cresce o texto (escala própria acima da do UIParent); abaixo dela, Kit.Readable compensa.
        local grow=math.max(1,v.root:GetEffectiveScale()/s.r.env.UIParent:GetEffectiveScale())
        local function physical(part,role)
            local value=s.n.FontAPI.Physical(part)
            local expected=typography[role]*typography.pixelsPerUIUnit*grow
            return math.abs(value-expected)<.01,string.format("%s: %.3f px, esperado %.3f",role,value,expected)
        end
        local ok,why=physical(v.window.title,"winTitle"); assert(ok,"título fora da escala: "..why)
        local row
        for _,control in ipairs(v.controls) do if control.row then row=control; break end end
        ok,why=physical(row.label,"winNav"); assert(ok,"linha fora da escala: "..why)
        assert(s.n.Window.AccountAudit(win))
        -- Metade do tamanho da escala (descontado o que a janela cresceu): a auditoria precisa recusar.
        v.window.title:SetScale(.5/grow)
        assert(not s.n.Window.AccountAudit(win),"Auditoria aceitou título com metade do tamanho da escala")
        U.Layout()
        assert(s.n.Window.AccountAudit(win),"Diagramação não compensou a escala da fonte")
    end
end)
t.configuration.questMoneyFixture=moneyFixture
-- Fundos dos botões visíveis sem a pintura do kit (texturas WHITE8X8 sem degradê = faixa branca).
local function unpainted(controls)
    local list={}
    for index,b in ipairs(controls or {}) do
        if b.shown then
            for _,group in ipairs({b.bg.c,b.bg.s}) do
                for _,texture in ipairs(group) do
                    if texture.shown and not texture.gradient then list[#list+1]="botão "..index..": "..tostring(b.label.text) end
                end
            end
        end
    end
    return list
end
t.configuration.questUnpainted=unpainted

t.test("registro: primeira abertura sem rolar pinta todas as linhas e mostra a recompensa em dinheiro",function()
    local s,U,Q,e=scene()
    -- 12.1.7: sem o global GetCoinTextureString; C_CurrencyInfo sem a função também cai no texto simples.
    e.GetCoinTextureString=nil; e.C_CurrencyInfo={}
    local faults={}
    s.n.DiagnosticAPI.Bind(function(entry) faults[#faults+1]=entry.code..": "..tostring(entry.message) end)
    U.UseFixture(moneyFixture(Q))
    assert(U.Toggle(true))
    local v=U.Surface()
    equal(#faults,0,table.concat(faults,"; "))
    local bad=unpainted(v.controls)
    equal(#bad,0,table.concat(bad,"; "))
    local reward
    for _,b in ipairs(v.controls) do if b.description and b.description:find("13 ouro 20 prata",1,true) then reward=b end end
    assert(reward,"recompensa em dinheiro ausente")
    e.C_CurrencyInfo={GetCoinTextureString=function(copper) return copper.."c" end}
    U.Query(""); assert(U.Surface().controls)
    local found=false
    for _,b in ipairs(U.Surface().controls) do if b.description and b.description:find("132000c",1,true) then found=true end end
    assert(found,"C_CurrencyInfo.GetCoinTextureString não usado")
end)

t.test("registro: formato compacto para 60 personagens e 35 missões",function()
    local _,_,Q=scene()
    local root,rows={chars={}},{}
    for i=1,35 do
        rows[i]={id=85000+i,zone=2400,kind=3,ready=i==1,complete=i==1,tracked=true,
            money=132000,xp=25000,objectives={{have=3,total=5},{done=true,have=1,total=1},{have=23,total=100}},
            rewards={{id=244000,count=1},{id=234001,count=10,choice=true}}}
    end
    local encoded=Q.Encode(rows)
    local copy=Q.Decode(encoded)
    equal(#copy,35); equal(copy[35].id,85035); equal(copy[1].objectives[3].have,23)
    assert(copy[1].ready and copy[1].complete and copy[1].tracked and copy[1].rewards[2].choice)
    equal(Q.Encode(copy),encoded)
    for i=1,60 do root.chars[i]={questLog=encoded} end
    assert(Q.Size(root)<150000); equal(Q.Size(root),76800)
end)

t.test("registro: filtros sem acento, ajuda, agrupamento e teclado",function()
    local _,U,Q=scene()
    local function count(q,mode)
        local rows=Q.List(Q.Fixture(),q,mode or 1,function() end)
        return #rows
    end
    equal(count(""),3); equal(count("@bruma"),2); equal(count("zona:vale"),3)
    equal(count("z:vale tipo:campanha -arquivo"),2); equal(count("t:diaria"),0)
    equal(count("nevoa"),1); equal(count("prontas"),2); equal(count("",3),2)
    assert(U.Toggle(true))
    local v=U.Surface()
    equal(#v.rows[1].holders,2); U.Key(v.root,"DOWN"); equal(U.Surface().selected,2)
    U.Query("prontas"); equal(#U.Surface().rows,2)
    U.Key(v.root,"ESCAPE"); assert(not v.root:IsShown())
end)

t.test("registro: composição da Identidade, filtros e regiões visíveis",function()
    local s,U=scene(2560,1440)
    local fixture=s.n.SelfTestFixtures.AccountQuests()
    equal(fixture.achievementCount,5)
    U.UseFixture(fixture)
    assert(U.Toggle(true))
    local v=U.Surface()
    equal(#v.rows,5); equal(v.rows[v.selected].title,"Reivindicação")
    equal(v.rows[v.selected].holders[1].links[1].title,"Bacia adentro")
    equal(#v.regions,6)
    for _,region in ipairs(v.regions) do assert(region.visible,region.name) end
    U.Query("prontas")
    v=U.Surface(); equal(#v.rows,0)
    for _,region in ipairs(v.regions) do assert(region.visible,region.name) end
end)

t.test("registro: leitura, eventos agrupados, atualização e texto assíncrono",function()
    local s,U,Q,e=scene()
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Aurora"},1)
    db.SetCharacter("outro",{name="Bruma"},1)
    local callback,queue,calls,amount,requests=nil,{},0,1,0
    local loaded=false
    s.n.AccountInventoryAPI.Me=function() return {guid="eu"} end
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) callback=fn end} end
    e.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    e.InCombatLockdown=function() return false end
    e.debugprofilestop=function() return 0 end
    e.GetQuestUiMapID=function() return 40 end
    e.GetQuestLogRewardXP=function() return 350 end
    e.GetQuestLogRewardMoney=function() return 100 end
    e.GetNumQuestLogRewards=function() return 1 end
    e.GetQuestLogRewardInfo=function() return "Arma",1,1,3,true,99 end
    e.C_QuestLog={
        GetQuestRewardCurrencies=function() return {{currencyID=81,totalRewardAmount=22}} end,
        GetNumQuestLogEntries=function() return 2 end,
        GetInfo=function(i) calls=calls+1; return i==1 and {isHeader=true} or {questID=10,title="Segredo",questClassification=2} end,
        GetTitleForQuestID=function() if loaded then return "Missão antiga" end end,
        GetQuestObjectives=function(id) if id==10 or loaded then return {{text="Tesouro",numFulfilled=amount,numRequired=2,finished=amount==2}} end end,
        IsComplete=function() return amount==2 end,ReadyForTurnIn=function() return amount==2 end,
        GetQuestWatchType=function() return 0 end,
        RequestLoadQuestByID=function() requests=requests+1 end,
    }
    local function drain() while #queue>0 do table.remove(queue,1)() end end
    Q.Initialize(db)
    callback(nil,"PLAYER_ENTERING_WORLD"); callback(nil,"QUEST_LOG_UPDATE"); drain()
    equal(calls,2)
    local char=db.Root().chars.eu
    assert(not char.questLog:find("Segredo",1,true)); equal(db.Root().chars.outro.questLog,nil)
    local v=Q.Decode(char.questLog)[1]
    equal(v.id,10); equal(v.zone,40); equal(v.kind,2); assert(v.tracked and not v.ready)
    equal(v.rewards[1].id,99); assert(v.rewards[2].currency); equal(v.rewards[2].count,22)
    amount=2; callback(nil,"QUEST_WATCH_UPDATE"); drain()
    v=Q.Decode(char.questLog)[1]
    assert(v.ready and v.objectives[1].done)
    equal(Q.Text(17,1),"Carregando…"); Q.Text(17,1); equal(requests,1)
    loaded=true; callback(nil,"QUEST_DATA_LOAD_RESULT",17,true); drain()
    equal(Q.Text(17,1),"Missão antiga")
end)

t.test("registro: rastrear, mapa, combate e ligações de Coleções",function()
    local s,U,Q,e=scene()
    local combat,watch,super,map=false,nil,0,nil
    e.InCombatLockdown=function() return combat end
    e.C_QuestLog={IsOnQuest=function(id) return id==1 end,GetQuestWatchType=function() return watch end,
        AddQuestWatch=function() watch=0; return true end,RemoveQuestWatch=function() watch=nil; return true end}
    e.C_SuperTrack={SetSuperTrackedQuestID=function(id) super=id end,GetSuperTrackedQuestID=function() return super end}
    e.QuestMapFrame_OpenToQuestDetails=function(id) map=id end
    assert(Q.Watch(1)); equal(super,1); assert(Q.Watch(1)); equal(super,0)
    assert(Q.Map(1)); equal(map,1); assert(not Q.Map(2))
    combat=true; assert(not Q.Watch(1)); assert(not Q.Map(1))
    e.C_MountJournal={GetMountFromItem=function(id) if id==2 then return 33 end end}
    e.C_TransmogCollection={GetItemInfo=function() return 99 end}
    s.n.Achievements.questLinks={[1]=44}
    local links=Q.Links({id=1,rewards={{id=2},{id=3}}})
    equal(#links,3); equal(links[1].id,44); equal(links[2].id,33); equal(links[3].id,3)
    combat=false
    local tab,id
    s.n.CollectionsUI={Toggle=function() return true end,SetTab=function(t,i) tab,id=t,i end}
    for _,l in ipairs(links) do assert(Q.Open(l)); equal(tab,l.tab); equal(id,l.id) end
end)

t.test("registro: integridade do cartão e arrasto pelo cabeçalho",function()
    local s,U,_,e=scene()
    assert(U.Toggle(true))
    local v,W=U.Surface(),s.n.Window
    local current=W.Isolate(v.frame)
    assert(W.Audit(current))
    local row
    for _,b in ipairs(current.controls) do if b.row then row=b; break end end
    assert(row and row.track:IsShown())
    row.icon:Hide(); assert(not W.Audit(current)); row.icon:Show()
    row.label:SetText("[x]"); assert(not W.Audit(current))
    local saved={cornerRight={x=1},qlog={scale=1}}
    W.profiles={Active=function() return "A" end,Pieces=function() return saved end,
        SetPieces=function(layout) saved=layout; return true end}
    local head=v.window.head
    local x,y=100,100
    e.GetCursorPosition=function() return x,y end
    e.InCombatLockdown=function() return false end
    v.frame.GetLeft=function() return 200 end
    v.frame.GetTop=function() return 610 end
    head:GetScript("OnMouseDown")(head,"LeftButton")
    x,y=-500,900
    head:GetScript("OnMouseUp")(head,"LeftButton")
    assert(saved.qlog.x<0 and saved.qlog.y>0)
    assert(W.Restore("qlog")); equal(saved.qlog.x,nil); equal(saved.qlog.scale,1); equal(saved.cornerRight.x,1)
    local a,b=W.Position(900,-5,300,400,1000,720)
    equal(a,700); equal(b,0)
end)

-- 0.55.0 (Roadmap 3.12): janelas redimensionáveis pelas bordas e cantos e estado lembrado por perfil.
t.test("registro: redimensionar pelas bordas ao vivo, mínimo e máximo na tela, texto do mesmo tamanho, combate recusa",function()
    local s=t.configuration.mountScene(1920,1080)
    local e=s.r.env
    t.loadModule("Integration/QuestRegister.lua",s.n,e)
    t.loadModule("Integration/QuestStories.lua",s.n,e)
    t.loadModule("Integration/QuestWindow.lua",s.n,e)
    local U,W=s.n.QuestWindow,s.n.Window
    local saved={}
    W.profiles={Active=function() return "A" end,Pieces=function() return saved end,SetPieces=function(layout) saved=layout; return true end}
    -- O provedor do Bootstrap: a camada do perfil com a prévia do arraste por cima.
    U.Initialize(s.settings,{Pieces=function() return W.WithPreview(saved) end})
    U.UseFixture(s.n.QuestRegister.Fixture())
    e.InCombatLockdown=function() return false end
    assert(U.Toggle(true))
    local v=U.Surface()
    local parts=v.window
    assert(parts.resizable,"a janela de missões não é redimensionável")
    equal(#parts.grips,8)
    local corner
    for _,g in ipairs(parts.grips) do if g.edges.B and g.edges.R then corner=g end end
    assert(corner,"canto de baixo à direita")
    local view=s.n.DiagnosticAPI.Dimensions(e.UIParent)
    local function rect()
        return s.n.Pieces.Place("qlog",view.viewportWidth,view.viewportHeight,s.n.FontAPI.Scale(s.settings.Read("textSize")),
            W.WithPreview(saved),{scale=s.settings.Read("interfaceScale"),alpha=s.settings.Read("pieceAlpha")})
    end
    local start=rect()
    local titleSize=s.n.FontAPI.Physical(parts.title)
    local x,y=500,500
    e.GetCursorPosition=function() return x,y end
    local scale=e.UIParent:GetEffectiveScale()
    -- Arrastar o canto para dentro: a prévia muda a janela ao vivo, uma vez por mudança; parado, nada se refaz.
    corner:GetScript("OnMouseDown")(corner,"LeftButton")
    x,y=x-2000*scale,y+2000*scale
    corner:GetScript("OnUpdate")(corner,.016)
    local live=U.Surface().window.relayouts
    equal(live,1)
    for _=1,30 do corner:GetScript("OnUpdate")(corner,.016) end
    equal(U.Surface().window.relayouts,live)
    assert(W.preview.qlog,"prévia do arraste")
    local small=rect()
    assert(small.limits and math.abs(small.width-small.limits.minWidth*small.scale)<.01,"largura abaixo do mínimo usável")
    assert(math.abs(small.height-small.limits.minHeight*small.scale)<.01,"altura abaixo do mínimo usável")
    -- O canto de cima à esquerda fica no lugar.
    assert(math.abs(small.left-start.left)<.01 and math.abs(small.top-start.top)<.01,"o canto oposto andou")
    -- O quadro da janela está em unidades da camada própria (escala k da peça).
    local frameWidth=v.frame:GetWidth()*small.scale
    assert(math.abs(frameWidth-small.width)<.5,string.format("o quadro não acompanhou a prévia: %.1f, esperado %.1f",frameWidth,small.width))
    corner:GetScript("OnMouseUp")(corner,"LeftButton")
    equal(W.preview.qlog,nil)
    assert(saved.qlog and saved.qlog.w and saved.qlog.h,"soltar não gravou o tamanho")
    -- Texto do mesmo tamanho com a janela pequena.
    U.Layout()
    assert(math.abs(s.n.FontAPI.Physical(U.Surface().window.title)-titleSize)<.01,"o texto mudou de tamanho")
    -- Para fora: nunca passa da área nem da tela.
    corner:GetScript("OnMouseDown")(corner,"LeftButton")
    x,y=x+9000*scale,y-9000*scale
    corner:GetScript("OnUpdate")(corner,.016)
    corner:GetScript("OnMouseUp")(corner,"LeftButton")
    U.Layout()
    local big=rect()
    assert(big.left>=-.01 and big.top>=-.01 and big.left+big.width<=view.viewportWidth+.01 and big.top+big.height<=view.viewportHeight+.01,
        "janela fora da tela no máximo")
    assert(big.width>start.width and big.height>=start.height,"o máximo não cresceu")
    assert(math.abs(s.n.FontAPI.Physical(U.Surface().window.title)-titleSize)<.01,"o texto mudou de tamanho no máximo")
    -- Tamanho guardado maior que a tela (outro monitor): volta para dentro.
    saved.qlog={w=900,h=400,x=-500,y=300}
    local inside=rect()
    assert(inside.left>=-.01 and inside.top>=-.01 and inside.left+inside.width<=view.viewportWidth+.01
        and inside.top+inside.height<=view.viewportHeight+.01,"estado fora da tela não voltou")
    -- Combate: a alça recusa com um aviso discreto e nada muda.
    local before=saved.qlog
    e.InCombatLockdown=function() return true end
    corner:GetScript("OnMouseDown")(corner,"LeftButton")
    equal(U.Surface().window.combatNotices,1)
    equal(corner:GetScript("OnUpdate"),nil)
    equal(saved.qlog,before)
    e.InCombatLockdown=function() return false end
    -- Restaurar tamanho: só w e h saem.
    assert(W.RestoreSize("qlog"))
    equal(saved.qlog.w,nil); equal(saved.qlog.h,nil); equal(saved.qlog.x,-500)
end)

t.test("registro: reabrir lembra filtro, ordem, busca e seleção por perfil; valor que não existe é ignorado",function()
    local s,U=scene()
    local W=s.n.Window
    assert(U.Toggle(true))
    U.Query("zona:Azsuna")
    assert(U.Toggle(false))
    local text=s.settings.Read("winState")
    assert(text:find("qlog:",1,true),"estado não gravado ao fechar: "..text)
    assert(#text<200,"estado grande demais: "..#text)
    -- Outra sessão: a janela relê o perfil na primeira abertura.
    U.Query("")
    U.Toggle(false)
    W.ForgetRecall("qlog")
    assert(U.Toggle(true))
    local box
    for _,f in ipairs(s.r.frames) do if f.kind=="EditBox" and f.GetText and f:GetText()=="zona:Azsuna" then box=f end end
    assert(box,"a busca não voltou")
    U.Toggle(false)
    -- Valores que a janela não tem (filtro 9, ordem 7) e lixo no campo são ignorados sem erro.
    assert(s.settings.Set("winState","qlog:mode=n9,sort=n7,selected=s%41"))
    W.ForgetRecall("qlog")
    assert(U.Toggle(true))
    U.Toggle(false)
    local map=s.n.WindowLayout.DecodeState(s.settings.Read("winState"))
    assert(map.qlog.mode~=9 and map.qlog.sort~=7,"valor inexistente aceito")
end)
