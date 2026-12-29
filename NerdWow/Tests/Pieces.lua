-- Peças, perfis, código de layout, modo de edição e o livro no visual do mockup (Fase 3.0b).
local t=...
local test,equal=t.test,t.equal
local function near(actual,expected,message)
    assert(math.abs(actual-expected)<.001,(message or "valor").." "..tostring(actual).." ~= "..tostring(expected))
end
local W,H=1920,1080
local function box() return {left=10,top=10,width=100,height=50} end

test("registro de peças valida, entrega cópias e só reconhece pares mútuos",function()
    local P=t.core().Pieces
    equal(P.Register({id="x"}),nil)
    equal(select(2,P.Register({id="quest",title="Outra",chapter="dialogue",anchor="TOPRIGHT",bounds=box})),"duplicate_piece")
    equal(select(2,P.Register({id="solo",title="Só",chapter="general",anchor="MIDDLE",bounds=box})),"invalid_piece")
    equal(select(2,P.Register({id="solo",title="Só",chapter="general",anchor="CENTER",bounds=box,pair="solo"})),"invalid_piece_pair")
    equal(select(2,P.Register({id="solo",title="Só",chapter="general",anchor="CENTER",bounds=box,scale=3})),"invalid_piece")
    assert(P.Register({id="solo",title="Só",chapter="general",anchor="CENTER",bounds=box,pair="quest"}))
    equal(P.Partner("quest"),"merchant"); equal(P.Partner("merchant"),"quest"); equal(P.Partner("solo"),nil)
    local spec=P.Get("quest"); spec.title="alterado"; equal(P.Get("quest").title,"Pergaminho de missão")
    local ids={}; for _,item in ipairs(P.List()) do ids[#ids+1]=item.id end
    equal(table.concat(ids,","),"conversation,quest,merchant,solo")
    equal(P.Get("conversation").movable,false); equal(P.Get("quest").movable,true); equal(P.Get("quest").hideable,false)
end)

test("camada do perfil descarta valores fora do formato e preserva peças desconhecidas",function()
    local P=t.core().Pieces
    local clean=P.Clean({quest={x=5,y=0/0,scale=9,alpha=.5,shown="sim"},futura={x=-3},["1ruim"]={x=1},longe={x=500},merchant="texto"})
    equal(clean.quest.x,5); equal(clean.quest.y,nil); equal(clean.quest.scale,nil); equal(clean.quest.alpha,.5); equal(clean.quest.shown,nil)
    equal(clean.futura.x,-3); equal(clean["1ruim"],nil); equal(clean.longe,nil); equal(clean.merchant,nil)
    equal(next(P.Clean("x")),nil)
end)

test("lugar da peça escala na âncora, cabe na área e aplica escala e opacidade gerais",function()
    local n=t.core(); local P=n.Pieces
    local paper=n.QuestPresentation.Paper(W,H); local area=n.QuestPresentation.PaperArea(W,H)
    local placed=P.Place("quest",W,H,nil,{},{scale=100,alpha=100})
    near(placed.left,paper.left); near(placed.top,paper.top); near(placed.width,paper.width); equal(placed.scale,1); equal(placed.alpha,1)
    equal(placed.x,0); equal(placed.y,0)
    -- Escala menor: a âncora (canto superior direito) fica parada.
    local small=P.Place("quest",W,H,nil,{},{scale=80,alpha=60})
    near(small.left+small.width,paper.left+paper.width); near(small.top,paper.top); near(small.scale,.8); near(small.alpha,.6)
    -- Escala maior que a área: diminui até caber.
    local big=P.Place("quest",W,H,nil,{quest={scale=2}},{scale=120})
    assert(big.scale<2*1.2); assert(big.top>=area.top-.001 and big.top+big.height<=area.bottom+.001)
    -- Deslocamento além da área: preso na borda e o x efetivo devolvido.
    local far=P.Place("quest",W,H,nil,{quest={x=-100,y=100}},{})
    near(far.left,area.left); near(far.top,area.top); assert(far.x>-100 and far.x<0); assert(far.y>0 and far.y<100)
    -- Peça fixa ignora deslocamento e escala; a opacidade vale.
    local bar=P.Place("conversation",W,H,nil,{conversation={x=30,scale=1.5,alpha=.5}},{scale=120,alpha=100})
    equal(bar.left,0); equal(bar.scale,1); near(bar.alpha,.5)
    equal(P.Place("quest",0,H,nil,{}),nil); equal(P.Place("ausente",W,H,nil,{}),nil)
end)

test("arrasto encaixa na grade, respeita a área, move o par e dois cliques restauram",function()
    local n=t.core(); local P=n.Pieces; local unit=H/100
    local layout,changed=P.Drag("quest",W,H,nil,{},{},0,0,-50,12,{snap=true,pair=true})
    equal(layout.quest.x,-5); equal(layout.quest.y,1); equal(#changed,2); equal(changed[2],"merchant")
    equal(layout.merchant.x,-5); equal(layout.merchant.y,1)
    local free=P.Drag("quest",W,H,nil,{},{},0,0,-50,0,{snap=false,pair=false})
    near(free.quest.x,-50/unit); equal(free.merchant,nil)
    -- Arrasto muito além do limite grava o lugar efetivo, dentro da área.
    local limit=P.Drag("quest",W,H,nil,{},{},0,0,-99999,99999,{snap=true})
    local placed=P.Place("quest",W,H,nil,limit,{})
    local area=n.QuestPresentation.PaperArea(W,H)
    near(placed.left,area.left); near(placed.top,area.top); assert(math.abs(limit.quest.x)<=P.LIMIT)
    equal(P.Drag("conversation",W,H,nil,{},{},0,0,10,10),nil)
    -- O que não é posição (escala, opacidade) sobrevive ao arrasto e à restauração.
    local kept=P.Drag("quest",W,H,nil,{quest={alpha=.5}},{},0,0,-50,0,{snap=true})
    equal(kept.quest.alpha,.5)
    local restored=P.Restore(kept,"quest",{pair=true}); equal(restored.quest.x,nil); equal(restored.quest.alpha,.5)
    local both=P.Restore(layout,"merchant",{pair=true}); equal(next(both),nil)
    local single=P.Restore(layout,"quest",{pair=false}); equal(single.quest,nil); equal(single.merchant.x,-5)
end)

local function profileScene()
    local n=t.core(); local handle,root=n.Settings.Open(nil)
    local manager=n.Profiles.Open(root,handle); local events={}
    handle.Subscribe(function(keys) for _,key in ipairs(keys) do events[#events+1]=key end end)
    return n,handle,root,manager,events
end

test("perfis por especialização: eventos, combate, migração e personagens",function()
    local n,h,root=profileScene()
    local combat,notices=false,0
    local m=n.Profiles.Open(root,h,{Locked=function() return combat end,Notify=function() notices=notices+1 end})
    local list={{id=62,name="A",icon=1},{id=63,name="B",icon=2},{id=64,name="C",icon=3}}
    assert(m.Bind("Player-1"))
    assert(not m.SpecState().enabled)
    assert(m.Create("Grupo"))
    assert(m.Create("Solo"))
    assert(m.Shared())
    m.ObserveSpecs(list,62)
    assert(m.SetAutomatic(true))
    assert(m.LinkSpec(62,"Grupo"))
    assert(m.LinkSpec(63,"Solo"))
    equal(m.Active(),"Grupo")
    assert(not m.Use("Solo") and not m.Shared())
    m.ObserveSpecs(list,62)
    equal(notices,1)
    m.ObserveSpecs({},nil)
    m.ObserveSpecs(list,nil)
    equal(m.Active(),"Grupo")
    combat=true
    m.ObserveSpecs(list,63)
    equal(m.SpecState().pending,"Solo")
    m.ObserveSpecs(list,64)
    equal(m.SpecState().pending,nil)
    m.ObserveSpecs(list,63)
    equal(m.Active(),"Grupo")
    equal(notices,1)
    combat=false
    m.ObserveSpecs(list,63)
    m.ObserveSpecs(list,63)
    equal(m.Active(),"Solo")
    equal(notices,2)
    assert(m.SetNotice(false))
    m.ObserveSpecs(list,62)
    equal(notices,2)
    assert(m.SetAutomatic(false))
    m.ObserveSpecs(list,63)
    equal(m.Active(),"Grupo")
    assert(m.Bind("Player-2"))
    m.ObserveSpecs(list,62)
    assert(m.SetAutomatic(true))
    assert(m.LinkSpec(62,"Solo"))
    assert(m.Rename("Outro"))
    equal(root.specByCharacter["Player-1"].links[63],"Outro")
    assert(m.Delete())
    equal(m.Active(),"Padrão")
    equal(root.specByCharacter["Player-1"].links[63],nil)
    equal(m.SpecState().links[62],nil)
    local oldCode=m.Export()
    local again,loaded=n.Settings.Open(t.roundtrip(root))
    local saved=n.Profiles.Open(loaded,again)
    assert(saved.Bind("Player-1"))
    equal(saved.SpecState().links[62],"Grupo")
    assert(not saved.SpecState().enabled)
    assert(saved.Import(oldCode))
    equal(saved.SpecState().links[62],"Grupo")
end)

test("perfis por especialização: pedido de recarga único por aplicação",function()
    local n,h,root,m=profileScene()
    assert(m.Bind("Player-1"))
    assert(m.Create("Grupo"))
    assert(h.Apply({playerFrameEnabled=false,targetFrameEnabled=false}))
    assert(m.Shared())
    local calls=0
    local function request() calls=calls+1 end
    for _,field in ipairs({"playerFrameEnabled","targetFrameEnabled"}) do
        h.Subscribe(function(keys)
            for _,key in ipairs(keys) do if key==field then h.AfterProfile(request) end end
        end)
    end
    m.ObserveSpecs({{id=62,name="A"}},62)
    assert(m.SetAutomatic(true))
    assert(m.LinkSpec(62,"Grupo"))
    equal(calls,1)
    m.ObserveSpecs({{id=62,name="A"}},62)
    equal(calls,1)
    assert(m.LinkSpec(62,"Padrão"))
    equal(calls,2)
end)

test("migração aditiva cria o Padrão a partir das configurações atuais e limpa perfis corrompidos",function()
    local n=t.core()
    local legacy={schemaVersion=1,minimapAngle=40,theme="horde",themeAuto=false,textSize=120,extension={keep=true},
        playerFrameEnabled=false,targetFrameEnabled=false,
        profiles={["Bom"]={values={interfaceScale=90,theme="inexistente"},pieces={quest={x=3}}},["ruim|nome"]={values={}},["Outro"]="texto"},
        profileByCharacter={["Player-1"]="Bom",["Player-2"]="Sumiu",[3]="Bom"}}
    local handle,root=n.Settings.Open(legacy)
    local manager=n.Profiles.Open(root,handle)
    equal(root.minimapAngle,40); equal(root.extension.keep,true)
    equal(root.profiles["Padrão"].values.theme,"horde"); equal(root.profiles["Padrão"].values.textSize,120)
    equal(root.profiles["Bom"].values.playerFrameEnabled,false)
    equal(root.profiles["Bom"].values.targetFrameEnabled,false)
    equal(root.profiles["Bom"].values.interfaceScale,90); equal(root.profiles["Bom"].values.theme,nil); equal(root.profiles["Bom"].pieces.quest.x,3)
    equal(root.profiles["ruim|nome"],nil); equal(root.profiles["Outro"],nil)
    equal(root.profileByCharacter["Player-1"],"Bom"); equal(root.profileByCharacter["Player-2"],nil); equal(root.profileByCharacter[3],nil)
    equal(table.concat(manager.List(),","),"Padrão,Bom")
    -- Personagem ligado ao perfil "Bom": os valores dele entram de uma vez; o que falta vem do padrão.
    assert(manager.Bind("Player-1","Thrall")); equal(manager.Active(),"Bom"); equal(handle.Read("interfaceScale"),90)
    equal(handle.Read("theme"),"nerdistorias"); equal(handle.Read("textSize"),100); equal(root.minimapAngle,40)
    -- Reabrir a raiz salva não repara nada nem perde perfis.
    local _,again,issues=n.Settings.Open(t.roundtrip(root)); equal(#issues,0); n.Profiles.Migrate(again)
    equal(again.profiles["Bom"].pieces.quest.x,3)
end)

test("perfis criam copiam renomeiam apagam e restauram sem tocar o que não é de perfil",function()
    local n,handle,root,m,events=profileScene()
    root.minimapAngle=12; handle.Set("dialogEnabled",false)
    assert(m.Bind("Player-7","Jaina")); equal(m.Active(),"Padrão"); equal(m.Character(),"Jaina")
    handle.Set("theme","horde"); equal(root.profiles["Padrão"].values.theme,"horde")
    m.SetPieces({quest={x=-5}}); equal(events[#events],"pieces")
    assert(m.Create()); equal(m.Active(),"Perfil"); equal(handle.Read("theme"),"nerdistorias"); equal(next(m.Pieces()),nil)
    assert(m.Create()); equal(m.Active(),"Perfil 2")
    assert(m.Use("Padrão")); equal(handle.Read("theme"),"horde"); equal(m.Pieces().quest.x,-5)
    assert(m.Copy()); equal(m.Active(),"Padrão (cópia)"); equal(handle.Read("theme"),"horde"); equal(m.Pieces().quest.x,-5)
    equal(select(2,m.Rename("Perfil")),"profile_exists"); equal(select(2,m.Rename("a:b")),"profile_name_invalid")
    equal(select(2,m.Rename(string.rep("x",33))),"profile_name_invalid")
    assert(m.Rename("  Raide  ")); equal(m.Active(),"Raide"); equal(root.profileByCharacter["Player-7"],"Raide")
    handle.Set("interfaceScale",110); equal(root.profiles["Raide"].values.interfaceScale,110)
    assert(m.Restore()); equal(handle.Read("interfaceScale"),100); equal(handle.Read("theme"),"nerdistorias"); equal(next(m.Pieces()),nil)
    assert(m.Delete()); equal(m.Active(),"Padrão"); equal(root.profiles["Raide"],nil); equal(root.profileByCharacter["Player-7"],"Padrão")
    equal(select(2,m.Delete()),"profile_default"); equal(select(2,m.Rename("Outro")),"profile_default")
    equal(select(2,m.Use("Inexistente")),"profile_unknown")
    -- Nada fora dos campos de perfil mudou.
    equal(root.minimapAngle,12); equal(root.dialogEnabled,false)
    -- Perfil próprio do personagem e volta ao Padrão da conta.
    assert(m.Own()); equal(m.Active(),"Jaina"); equal(m.IsOwn(),true); assert(m.Shared()); equal(m.IsOwn(),false)
    -- Limite de perfis.
    while #m.List()<n.Profiles.MAX do assert(m.Create()) end
    equal(select(2,m.Create()),"profile_limit"); equal(select(2,m.Copy()),"profile_limit")
end)

test("perfis prontos aplicam só chaves existentes, mantêm o tema e o Curandeiro fica em breve",function()
    local _,handle,_,m=profileScene()
    handle.Set("themeAuto",false); handle.Set("theme","druid"); handle.Set("textSize",120); m.SetPieces({quest={x=4}})
    assert(m.Preset("compact")); equal(handle.Read("interfaceScale"),90); equal(handle.Read("theme"),"druid")
    equal(handle.Read("themeAuto"),false); equal(handle.Read("textSize"),100); equal(next(m.Pieces()),nil)
    assert(m.Preset("clean")); equal(handle.Read("pieceAlpha"),60); equal(handle.Read("interfaceScale"),100)
    equal(select(2,m.Preset("healer")),"profile_preset_soon"); equal(handle.Read("pieceAlpha"),60)
    equal(select(2,m.Preset("ausente")),"profile_preset_unknown")
    local available={}; for _,preset in ipairs(m.Presets()) do available[preset.id]=preset.available end
    equal(available.default,true); equal(available.compact,true); equal(available.clean,true); equal(available.healer,false)
end)

test("código de layout faz ida e volta, valida versão soma e valores e nunca executa o texto",function()
    local n,handle,root,m=profileScene()
    handle.Set("interfaceScale",85); handle.Set("theme","hunter"); handle.Set("themeAuto",false); m.SetPieces({quest={x=-7.25,y=3},merchant={x=-7.25}})
    local code=m.Export(); assert(code:match("^NW1:.+:%x%x%x%x$")); assert(#code<=n.Profiles.CODE_MAX)
    local values,pieces=n.Profiles.Decode(code)
    equal(values.interfaceScale,85); equal(values.theme,"hunter"); equal(values.themeAuto,false); equal(pieces.quest.x,-7.25); equal(pieces.quest.y,3)
    -- Outro personagem importa: aplica tudo de uma vez.
    assert(m.Create()); equal(handle.Read("theme"),"nerdistorias")
    assert(m.Import("  "..code.."\n")); equal(handle.Read("interfaceScale"),85); equal(handle.Read("theme"),"hunter"); equal(m.Pieces().quest.x,-7.25)
    -- Códigos ruins: nada muda.
    local before=t.serialize(root)
    local body=code:match("^NW1:(.*):%x%x%x%x$")
    local function sum(text) local s=0; for i=1,#text do s=(s*31+text:byte(i))%65536 end; return string.format("%04x",s) end
    for _,case in ipairs({{"","code_empty"},{"   ","code_empty"},{"olá","code_invalid"},{"NW1:sem soma","code_invalid"},
        {"NW9:"..body..":"..sum(body),"code_version"},{"NW1:"..body:sub(1,-3)..":"..sum(body),"code_damaged"},
        {"NW1:interfaceScale=999:"..sum("interfaceScale=999"),"code_invalid"},
        {"NW1:theme=os.exit:"..sum("theme=os.exit"),"code_invalid"},
        {"NW1:@quest=500,0:"..sum("@quest=500,0"),"code_invalid"},
        {"NW1:"..string.rep("a",5000)..":0000","code_invalid"}}) do
        local ok,code2=m.Import(case[1]); equal(ok,nil); equal(code2,case[2]); equal(t.serialize(root),before)
    end
    equal(select(2,n.Profiles.Decode(nil)),"code_invalid")
    -- Campo desconhecido (de uma versão mais nova) é ignorado sem falhar.
    local future="campoFuturo=1;interfaceScale=95"
    assert(m.Import("NW1:"..future..":"..sum(future))); equal(handle.Read("interfaceScale"),95); equal(root.campoFuturo,nil)
end)

-- Modo de edição sobre o renderer de teste (frames comuns; nenhum protegido).
local function editScene(size)
    local s=t.configuration.scene(); size=size or {W,H}; s.r.parent:SetSize(size[1],size[2])
    return s,s.n.EditMode
end
local function inside(frame,width,height)
    local x,y=frame.points[1][4],-frame.points[1][5]
    return x>=-.001 and y>=-.001 and x+frame.width<=width+.001 and y+frame.height<=height+.001
end

test("modo de edição abre fora de combate, fecha o livro e mostra contornos nomeados dentro da tela",function()
    for _,size in ipairs({{1920,1080},{3440,1440},{5120,1440},{1280,720}}) do
        local s,E=editScene(size)
        s.combat=true; equal(E.Open(),false); equal(s.messages[#s.messages],s.n.Text.editCombat); equal(E.IsOpen(),false)
        s.combat=false; s.open(); assert(E.Open(),t.serialize(s.records)); equal(s.n.ConfigurationUI.IsOpen(),false); equal(E.IsOpen(),true)
        equal(s.messages[#s.messages],s.n.Text.editOpened)
        local surface=E.Surface(); equal(surface.root.strata,"FULLSCREEN_DIALOG"); equal(surface.root.mouse,false)
        assert(surface.ghosts.quest and surface.ghosts.merchant); equal(surface.ghosts.conversation,nil)
        for id,ghost in pairs(surface.ghosts) do assert(inside(ghost,size[1],size[2]),"contorno fora da tela: "..id) end
        assert(s.region("Pergaminho de missão")); assert(s.region("Comércio"))
        -- 0.19.0: sem barra e sem véu; o carimbo avisa e a grade de 2u fica à vista.
        equal(surface.toolbar,nil); equal(surface.stampLabel.text,s.n.Text.editStamp); equal(surface.stamp.shown,true)
        local u=math.min(size[1]/100,size[2]*1.7778/100); local lines=0
        for _,line in ipairs(surface.grid) do if line.shown then lines=lines+1 end end
        equal(lines,math.ceil(size[1]/(2*u)-1e-6)+math.ceil(size[2]/(2*u)-1e-6)+1)
        for _,ghost in pairs(surface.ghosts) do equal(ghost.edges[1].tint[4],.85); equal(ghost.veil,nil) end
        surface.root.scripts.OnKeyDown(surface.root,"ESCAPE"); equal(E.IsOpen(),false); equal(#s.records,0)
    end
end)

test("modo de edição: títulos independentes e bloco protegido apenas medido",function()
    for _,percent in ipairs({85,100,130}) do
        local s,E=editScene({1280,720})
        s.settings.Set("textSize",percent)
        local block={IsVisible=function() return true end,GetRect=function() return 380,10,520,140 end,
            GetEffectiveScale=function() return 1 end}
        s.r.parent.GetEffectiveScale=function() return 1 end
        s.n.ActionBarsUI={Surface=function() return {root=block} end}
        assert(E.Open(true),t.serialize(s.records))
        local surface=E.Surface()
        equal(surface.stamp.shown,false)
        equal(surface.ghosts.actionBars.name.text,"Bloco central")
        equal(surface.ghosts.actionBars.mouse,false)
        local used={}
        for id,g in pairs(surface.ghosts) do
            local tag=g.tag
            assert(inside(tag,1280,720),id)
            local x,y=tag.points[1][4],-tag.points[1][5]
            for _,r in ipairs(used) do
                assert(x>=r.right or x+tag.width<=r.left or y>=r.bottom or y+tag.height<=r.top,id)
            end
            used[#used+1]={left=x,top=y,right=x+tag.width,bottom=y+tag.height}
        end
        local tag=surface.ghosts.quest.tag
        tag.scripts.OnMouseDown(tag,"LeftButton"); E.Move(-60,0); tag.scripts.OnMouseUp(tag)
        assert(s.profiles.Pieces().quest)
        E.Close()
    end
end)

test("arrasto do modo de edição respeita limites, encaixe e par e dois cliques devolvem ao lugar",function()
    local s,E=editScene(); assert(E.Open())
    local quest=E.Surface().ghosts.quest; local area=s.n.QuestPresentation.PaperArea(W,H)
    quest.scripts.OnMouseDown(quest,"LeftButton"); E.Move(-99999,99999)
    near(quest.points[1][4],area.left,"limite esquerdo"); near(-quest.points[1][5],area.top,"limite superior")
    equal(next(s.profiles.Pieces()),nil) -- nada gravado durante o arrasto
    quest.scripts.OnMouseUp(quest)
    local saved=s.profiles.Pieces(); assert(saved.quest.x<0 and saved.quest.y>0); assert(saved.merchant)
    quest.scripts.OnDoubleClick(quest); equal(next(s.profiles.Pieces()),nil)
    -- Encaixe de .5u do mockup (em unidades de 1% da altura) e o par desligado.
    local unit=H/100; local step=.5*math.min(W/100,H*1.7778/100)/unit
    local snapped=math.floor(-50/unit/step+.5)*step
    s.settings.Set("pairMove",false)
    quest.scripts.OnMouseDown(quest,"LeftButton"); E.Move(-50,0)
    assert(quest.edges[1].texture:find("WHITE8X8",1,true)) -- contínuo durante o arrasto
    quest.scripts.OnMouseUp(quest)
    near(s.profiles.Pieces().quest.x,snapped); equal(s.profiles.Pieces().merchant,nil)
    assert(quest.edges[1].texture:find("dash",1,true)) -- tracejado de novo ao soltar
    s.settings.Set("gridSnap",false)
    quest.scripts.OnMouseDown(quest,"LeftButton"); E.Move(-50,0); quest.scripts.OnMouseUp(quest)
    near(s.profiles.Pieces().quest.x,snapped-50/unit)
    E.Close(); equal(#s.records,0)
end)

-- 0.20.0: fonte injetável do cursor. O arrasto passa pelo OnMouseDown, pelo OnUpdate (que lê a fonte) e pelo
-- OnMouseUp, o mesmo caminho do mouse real; sem fonte, volta a valer GetCursorPosition.
test("fonte injetável do cursor percorre o caminho real do arrasto: encaixe, par, limite, dois cliques e Esc",function()
    local s,E=editScene(); assert(E.Open())
    local root=E.Surface().root; local quest=E.Surface().ghosts.quest
    -- Posições em unidades do UIParent; a fonte entrega pixels, como GetCursorPosition.
    local scale=s.r.env.UIParent:GetEffectiveScale()
    local pointer={x=500,y=400}; local reads=0
    E.SetCursorSource(function() reads=reads+1; return pointer.x*scale,pointer.y*scale end)
    equal(type(E.CursorSource()),"function")
    quest.scripts.OnMouseDown(quest,"LeftButton")
    assert(root.scripts.OnUpdate,"arrasto real instala o OnUpdate")
    pointer.x=500-37.3; root.scripts.OnUpdate(root,.016)
    equal(next(s.profiles.Pieces()),nil) -- nada gravado durante o arrasto
    quest.scripts.OnMouseUp(quest,"LeftButton"); equal(root.scripts.OnUpdate,nil)
    assert(reads>=2,"a fonte foi lida no início e no movimento")
    local unit=H/100; local step=.5*math.min(W/100,H*1.7778/100)/unit
    local snapped=math.floor(-37.3/unit/step+.5)*step
    near(s.profiles.Pieces().quest.x,snapped); near(s.profiles.Pieces().merchant.x,snapped)
    quest.scripts.OnDoubleClick(quest); equal(next(s.profiles.Pieces()),nil)
    -- Limite: o contorno para na área do pergaminho mesmo com a posição sintética fora da tela.
    local area=s.n.QuestPresentation.PaperArea(W,H)
    pointer.x,pointer.y=500,400; quest.scripts.OnMouseDown(quest,"LeftButton")
    pointer.x,pointer.y=-99999,99999; root.scripts.OnUpdate(root,.016)
    near(quest.points[1][4],area.left,"limite esquerdo"); near(-quest.points[1][5],area.top,"limite superior")
    -- Esc no meio do arrasto: sai gravando o que já foi arrastado.
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(E.IsOpen(),false); assert(s.profiles.Pieces().quest)
    -- Sem fonte, o cursor real (GetCursorPosition) volta a valer.
    E.SetCursorSource(nil); equal(E.CursorSource(),nil); E.SetCursorSource("texto"); equal(E.CursorSource(),nil)
    equal(#s.records,0)
end)

test("combate fecha o modo de edição salvando o arrasto e Esc sai sem engolir outras teclas",function()
    local s,E=editScene(); assert(E.Open())
    local quest=E.Surface().ghosts.quest
    quest.scripts.OnMouseDown(quest,"LeftButton"); E.Move(-50,0)
    E.Handle("PLAYER_REGEN_DISABLED"); s.combat=true
    equal(E.IsOpen(),false); equal(s.messages[#s.messages],s.n.Text.editCombatLeft)
    -- Grava o arrasto em curso, já no encaixe de .5u (W, H: tela da cena).
    local unit=H/100; local step=.5*math.min(W/100,H*1.7778/100)/unit
    near(s.profiles.Pieces().quest.x,math.floor(-50/unit/step+.5)*step)
    equal(E.Surface().root.shown,false)
    -- Em combate, nada abre; fim de combate não reabre.
    equal(E.Open(),false); s.combat=false; E.Handle("PLAYER_REGEN_ENABLED"); equal(E.IsOpen(),false)
    assert(E.Open()); local root=E.Surface().root
    root.scripts.OnKeyDown(root,"W"); equal(root.propagate,true); equal(E.IsOpen(),true)
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(root.propagate,false); equal(E.IsOpen(),false)
    assert(E.Open()); E.Handle("PLAYER_LEAVING_WORLD"); equal(E.IsOpen(),false); equal(#s.records,0)
end)

test("janela abre o modo de edição pelo rodapé e Voltar posições limpa só as peças do perfil",function()
    local s,E=editScene(); s.profiles.SetPieces({quest={x=-5}}); s.settings.Set("theme","horde"); s.open()
    local edit=s.button("Modo de edição"); edit.scripts.OnClick(edit); equal(E.IsOpen(),true); equal(s.n.ConfigurationUI.IsOpen(),false)
    E.Close(); s.open(); s.select("Voltar posições"); equal(next(s.profiles.Pieces()),nil); equal(s.root.theme,"horde")
    -- 0.19.0: Restaurar padrões aplica direto; o modo de edição só abre pelo rodapé.
    s.profiles.SetPieces({quest={x=-5}}); s.select("Restaurar padrões")
    equal(next(s.profiles.Pieces()),nil); equal(s.root.theme,"nerdistorias")
    s.select("Modo de edição"); equal(E.IsOpen(),true); E.Close(); equal(#s.records,0)
end)

test("perfis por especialização: página, associação e dados fictícios",function()
    local s=t.configuration.scene()
    assert(s.profiles.Bind("Player-1"))
    s.profiles.ObserveSpecs({{id=62,name="Arcano",icon=135932}},62)
    s.open(); s.select("Perfis")
    assert(s.region("Trocar com a especialização"))
    assert(s.region("Arcano"))
    local toggle=assert(s.control("auto","Button"))
    toggle.scripts.OnClick(toggle)
    assert(s.profiles.SpecState().enabled)
    assert(not s.profiles.Use("Padrão"))
    local before=t.serialize(s.root)
    s.n.ConfigurationUI.SetSpecFixture("pending")
    assert(s.region("Solo · pendente"))
    assert(s.region("Fogo"))
    s.n.ConfigurationUI.SetSpecFixture(nil)
    equal(t.serialize(s.root),before)
    assert(not s.region("Fogo"))
    equal(#s.records,0)
end)

test("capítulo Perfis troca cria apaga e leva o layout por código com mensagens claras",function()
    local s=t.configuration.scene(); assert(s.profiles.Bind("Player-9","Thrall")); s.open(); s.select("Perfis")
    assert(s.region("PERFIL EM USO") or s.region("Perfil em uso")); assert(s.region("Compacto")); assert(s.region("Curandeiro em grupo"))
    local delete=s.control("delete","Button"); equal(delete.enabled,false)
    -- Exportar seleciona o código para Ctrl+C.
    s.select("Copiar meu layout"); local code=s.control("code","EditBox"); assert(code.text:find("^NW1:")); equal(code.highlighted,true)
    assert(s.region(s.n.Text.profileExported)); code:ClearFocus()
    -- Código inválido: mensagem clara e nada muda.
    code:SetText("não é código"); code.scripts.OnTextChanged(code,true); s.select("Usar o código")
    assert(s.region(s.n.Text.profileErrors.code_invalid)); equal(s.root.interfaceScale,100)
    -- Código de outra pessoa.
    local other=s.n.Profiles.Encode({interfaceScale=90,theme="horde",themeAuto=false},{quest={x=-5,y=2}})
    code=s.control("code","EditBox"); code:SetText(other); code.scripts.OnTextChanged(code,true); s.select("Usar o código")
    equal(s.root.interfaceScale,90); equal(s.root.theme,"horde"); equal(s.profiles.Pieces().quest.x,-5)
    -- Perfil pronto em cartão; o em breve não executa.
    s.select("Tela limpa"); equal(s.root.pieceAlpha,60)
    local healer=s.control("preset_healer","Button"); equal(healer.enabled,false); healer.scripts.OnClick(healer)
    -- Criar, renomear com Enter, apagar com confirmação.
    s.select("Criar"); equal(s.profiles.Active(),"Perfil"); assert(s.region(string.format(s.n.Text.profileApplied,"Perfil")))
    local name=s.control("name","EditBox"); equal(name.enabled,true); name:SetFocus(); name:SetText("Raide")
    name.scripts.OnTextChanged(name,true); equal(s.profiles.Active(),"Perfil") -- só grava no Enter
    name.scripts.OnEnterPressed(name); equal(s.profiles.Active(),"Raide")
    s.select("Apagar"); assert(s.region("Apagar o perfil?")); s.select("Cancelar"); equal(s.profiles.Active(),"Raide")
    s.select("Apagar"); s.select("Apagar"); equal(s.profiles.Active(),"Padrão"); equal(s.root.profiles["Raide"],nil)
    -- Perfil próprio por seleção segmentada.
    s.select("Perfil próprio"); equal(s.profiles.Active(),"Thrall"); equal(s.profiles.IsOwn(),true)
    s.select("Padrão da conta"); equal(s.profiles.Active(),"Padrão")
    equal(#s.records,0); s.n.ConfigurationUI.Close()
end)

test("teclado do livro: Tab percorre controles, setas ajustam, Enter alterna e Esc fecha",function()
    local s=t.configuration.scene(); local root=s.open()
    root.scripts.OnKeyDown(root,"TAB"); equal(root.propagate,false)
    local view=s.n.ConfigurationUI.View()
    local scale=s.control("interfaceScale","Slider"); equal(view.Focused(),scale)
    root.scripts.OnKeyDown(root,"RIGHT"); equal(s.root.interfaceScale,105)
    root.scripts.OnKeyDown(root,"LEFT"); root.scripts.OnKeyDown(root,"LEFT"); equal(s.root.interfaceScale,95)
    root.scripts.OnKeyDown(root,"TAB"); root.scripts.OnKeyDown(root,"RIGHT"); equal(s.root.textSize,105)
    -- Capítulo Temas. Interruptor: Enter alterna; setas escolhem desligado/ligado.
    s.select("Temas")
    local switch
    for _=1,10 do
        root.scripts.OnKeyDown(root,"TAB")
        local auto=s.control("themeAuto","Button"); if auto and view.Focused()==auto then switch=auto; break end
    end
    -- Automático desligado por padrão (0.22.0): Enter liga, esquerda desliga, direita liga.
    assert(switch); root.scripts.OnKeyDown(root,"ENTER"); equal(s.root.themeAuto,true)
    root.scripts.OnKeyDown(root,"LEFT"); equal(s.root.themeAuto,false)
    root.scripts.OnKeyDown(root,"RIGHT"); equal(s.root.themeAuto,true)
    -- Cartões de tema: setas trocam a escolha na ordem de Themes.ORDER.
    local function onTheme() local f=view.Focused(); return f and f.parent.parent and f.parent.parent.spec and f.parent.parent.spec.id=="theme" end
    for _=1,20 do root.scripts.OnKeyDown(root,"TAB"); if onTheme() then break end end
    assert(onTheme()); local order=s.n.DialogueThemes.ORDER; local position
    for index,key in ipairs(order) do if key==s.root.theme then position=index end end
    root.scripts.OnKeyDown(root,"RIGHT"); equal(s.root.theme,order[position+1]); equal(s.root.themeAuto,false)
    -- Tecla alheia continua no jogo; Esc fecha.
    root.scripts.OnKeyDown(root,"W"); equal(root.propagate,true)
    root.scripts.OnKeyDown(root,"ESCAPE"); equal(s.n.ConfigurationUI.IsOpen(),false); equal(#s.records,0)
end)

-- Geometria da janela: sete temas × 80, 100 e 140% em três telas; nada sai da janela, nada é cortado.
test("janela da Tela 2 acomoda capítulos e rodapé nos sete temas em 80 100 e 140",function()
    local visible=t.configuration.visible
    local count=0
    for _,theme in ipairs({"nerdistorias","alliance","horde","quelthalas","neutral","druid","hunter"}) do
        for _,percent in ipairs({80,100,140}) do
            for _,size in ipairs({{1920,1080},{3440,1440},{1280,720}}) do
                local s=t.configuration.scene(); s.r.parent:SetSize(size[1],size[2])
                s.settings.Set("themeAuto",false); s.settings.Set("theme",theme); s.settings.Set("textSize",percent)
                s.open()
                for _,chapter in ipairs({"Geral","Bolsa","Diálogo","Temas","Perfis","Sobre"}) do
                    s.select(chapter); equal(s.n.ConfigurationUI.IsOpen(),true)
                    for _,region in ipairs(s.r.regions) do
                        if region.kind=="FontString" and region.text and region.text~="" and visible(region) and region.wrap~=false then
                            assert(region:GetHeight()+.01>=region:GetStringHeight(),"texto cortado: "..region.text.." "..theme.." "..percent)
                        end
                    end
                    for _,frame in ipairs(s.r.frames) do
                        if frame.parent and frame.parent.spec and visible(frame) and frame.points[1] and frame.points[1][2]==frame.parent then
                            assert(frame.points[1][4]+frame.width<=frame.parent.width+.01,"controle passa da linha: "..tostring(frame.parent.spec.id))
                        end
                    end
                    local back=assert(s.button("Concluir")); local reset=assert(s.button("Restaurar padrões")); local edit=assert(s.button("Modo de edição"))
                    assert(edit.points[1][4]+edit.width<=reset.points[1][4]+.01)
                    if back.points[1][5]==reset.points[1][5] then assert(reset.points[1][4]+reset.width<=back.points[1][4]+.01)
                    else assert(-back.points[1][5]>=-reset.points[1][5]+reset.height-.01) end
                    assert(back.points[1][4]+back.width<=back.parent.width+.01,"rodapé passa do papel "..theme.." "..percent)
                    assert(-back.points[1][5]+back.height<=back.parent.height+.01)
                end
                equal(#s.records,0); s.n.ConfigurationUI.Close(); count=count+1
            end
        end
    end
    equal(count,63)
end)

test("comando editar abre o modo de edição pelo cliente e ajuda cita o comando",function()
    -- O cliente falso tem frames mínimos: aqui vale o roteamento; a abertura real é coberta na cena do livro.
    local c=t.client(); local opens=0; c.namespace.EditMode.Open=function() opens=opens+1; return true end
    c.start(); c.command("editar"); c.command(" EDITAR "); equal(opens,2)
    c.command("ajuda"); assert(c.messages[#c.messages]:find("/nerdwow editar",1,true))
end)

-- 0.55.0 (Roadmap 3.12, "Janelas redimensionáveis pelas bordas"): tamanho por perfil na camada de peças.
test("peças redimensionáveis: tamanho guardado, mínimo usável, máximo na tela, canto fixo e restaurar tamanho",function()
    local P=t.core().Pieces
    local function bounds(width,height) return {left=width-600-20,top=height-400-30,width=600,height=400} end
    assert(P.Register({id="janela",title="Janela",chapter="bag",anchor="BOTTOMRIGHT",bounds=bounds,resizable=true,
        minSize=function() return {width=300,height=200} end}))
    assert(P.Register({id="fixa",title="Fixa",chapter="bag",anchor="TOPLEFT",bounds=box}))
    local unit=H/100
    -- Sem tamanho guardado: o padrão, com os limites informados.
    local p=P.Place("janela",W,H,nil,{},nil)
    near(p.width,600); near(p.height,400); equal(p.sized,false)
    near(p.limits.minWidth,300); near(p.limits.maxWidth,W); near(p.limits.maxHeight,H)
    -- Arrastar a borda esquerda e o alto: o canto de baixo à direita fica no lugar; o texto não muda (escala 1).
    local layer,placed=P.Resize("janela",W,H,nil,{},nil,{left=p.left-200,top=p.top-100,width=800,height=500})
    near(placed.width,800); near(placed.height,500); near(placed.scale,1)
    near(placed.left+placed.width,p.left+p.width); near(placed.top+placed.height,p.top+p.height)
    near(layer.janela.w,800/unit); near(layer.janela.h,500/unit)
    -- Âncora no canto de baixo à direita: crescer para cima e para a esquerda não desloca a peça.
    equal(layer.janela.x,nil); equal(layer.janela.y,nil)
    -- Puxar a borda direita (a esquerda fica): agora há deslocamento.
    layer,placed=P.Resize("janela",W,H,nil,layer,nil,{left=placed.left,top=placed.top,width=placed.width-50,height=placed.height})
    near(placed.width,750); assert(layer.janela.x and layer.janela.x<0,"deslocamento da borda direita")
    -- A camada limpa conserva w e h; valores fora do formato caem.
    local clean=P.Clean({janela={w=layer.janela.w,h=layer.janela.h},outra={w=0,h=900},mais={w=0/0}})
    near(clean.janela.w,layer.janela.w); equal(clean.outra,nil); equal(clean.mais,nil)
    -- Menor que o mínimo e maior que a tela: fica no mínimo e no máximo; a escala nunca diminui por causa do tamanho.
    local _,small=P.Resize("janela",W,H,nil,{},nil,{left=p.left,top=p.top,width=10,height=10})
    near(small.width,300); near(small.height,200); near(small.scale,1)
    local _,huge=P.Resize("janela",W,H,nil,{},nil,{left=-500,top=-500,width=9000,height=9000})
    near(huge.width,W); near(huge.height,H); near(huge.left,0); near(huge.top,0); near(huge.scale,1)
    -- Estado guardado que não cabe mais (tela menor): volta para dentro, no tamanho que cabe.
    local back=P.Place("janela",1280,720,nil,layer,nil)
    assert(back.left>=0 and back.top>=0 and back.left+back.width<=1280+1e-6 and back.top+back.height<=720+1e-6,"fora da tela")
    near(back.scale,1)
    -- Restaurar tamanho: só w e h saem; posição guardada fica.
    local restored=P.RestoreSize(layer,"janela")
    equal(restored.janela.w,nil); equal(restored.janela.h,nil); assert(restored.janela.x~=nil)
    -- Restaurar posição: só x e y saem; o tamanho fica.
    local moved=P.Restore(layer,"janela")
    equal(moved.janela.x,nil); near(moved.janela.w,layer.janela.w)
    -- Peça sem redimensionar: recusa e ignora w e h guardados.
    equal(P.Resize("fixa",W,H,nil,{},nil,{left=0,top=0,width=500,height=500}),nil)
    near(P.Place("fixa",W,H,nil,{fixa={w=90,h=90}},nil).width,100)
end)
