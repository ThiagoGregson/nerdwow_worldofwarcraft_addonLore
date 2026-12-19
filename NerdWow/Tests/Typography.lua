local t=...
local test,equal=t.test,t.equal
local resolutions={{1920,1080},{2560,1440},{3440,1440},{5120,1440},{3840,2160}}
local scales={.64,.8,1,1.25}
local percentages={80,100,140}
local function near(actual,expected) assert(math.abs(actual-expected)<.00001,tostring(actual).." ~= "..tostring(expected)) end
local function viewport(r,size,scale)
    r.uiScale=scale; r.parent:SetSize(size[1]/scale,size[2]/scale)
end
local function inView(object,root)
    while object do
        if not object.shown or object.alpha==0 then return false end
        if object==root then return true end
        object=object.parent
    end
    return false
end
local function readable(r,root,scale)
    for _,region in ipairs(r.regions) do
        if (region.kind=="FontString" or region.kind=="EditBox") and inView(region,root) and region.text and region.text~="" then
            assert(region.size*scale>=13-.00001,"texto abaixo do piso: "..region.text)
            if region.kind=="FontString" then
                assert(region:GetHeight()+.01>=region:GetStringHeight(),"altura corta texto: "..region.text)
            end
        end
    end
end
local function finish(root)
    if root.scripts.OnUpdate then root.scripts.OnUpdate(root,2) end
end
local function lineLimit(r,n,size)
    local meter=r.parent:CreateFontString()
    meter:SetPoint("TOPLEFT",r.parent,"TOPLEFT",0,0); meter:SetSize(100000,100000); meter:Show()
    n.FontAPI.Apply(meter,"body",size)
    meter:SetText(n.Conversation.LINE_SAMPLE)
    return meter:GetUnboundedStringWidth()
end

test("escala pura por altura física mantém piso e proporções em cinco resoluções",function()
    local n=t.core()
    for _,size in ipairs(resolutions) do for _,scale in ipairs(scales) do for _,percent in ipairs(percentages) do
        local p=assert(n.Typography.Build(size[2],scale,percent))
        -- Corpo: fórmula linear, com o piso de leitura do Menu (.52·32/1080 da altura física).
        local body=math.max(3+size[2]/72,size[2]*.52*32/1080)*percent/100
        near(p.body*scale,body); near(p.note*scale,math.max(13,body*.85))
        -- Escala única: pequeno .85 (piso 13), normal 1, médio 1.15, grande 1.3, abertura 1.6.
        near(p.heading/p.body,1); near(p.speech/p.body,1); near(p.italic/p.body,1)
        near(p.name/p.body,1.15); near(p.title/p.body,1.3); near(p.opening/p.body,1.6)
        near(p.number,p.note); near(p.caption,p.note); near(p.small,p.note)
        near(p.initial/p.body,2); near(p.unit*18,p.body)
        for _,spec in ipairs(n.Typography.Roles()) do
            assert(p[spec.role]*scale>=13-.00001)
            -- Escala única (19/12/2026): todo papel, inclusive os das janelas, é um degrau; nenhum fica abaixo da nota.
            near(p[spec.role],p[spec.step]); assert(p[spec.role]>=p.note-.00001,spec.role)
        end
    end end end
    near(n.Typography.Build(1080,1).body,18); near(n.Typography.Build(1440,1).body,23)
    -- Em 4K o corpo do Menu (33,28 px) supera a fórmula linear (33 px): vale o do Menu.
    near(n.Typography.Build(2160,1).body,2160*.52*32/1080)
    local low=n.Typography.Build(720,1,80); equal(low.body,13); equal(low.note,13)
end)

test("papéis tipográficos são definidos num só lugar com face e degrau válidos",function()
    local n=t.core(); local faces={regular=true,italic=true,semibold=true,bold=true,medium=true}
    -- 11 papéis da escala, 29 das janelas e 2 do carimbo e do modo de edição.
    local roles=n.Typography.Roles(); equal(#roles,42)
    for _,spec in ipairs(roles) do
        assert(faces[spec.face],spec.role)
        equal(spec.ratio,nil); assert(n.Typography.STEPS[spec.step],spec.role)
        equal(n.Typography.Face(spec.role),spec.face)
    end
    equal(n.Typography.Face("Cinzel-Bold"),nil); equal(n.Typography.Face("title"),"bold"); equal(n.Typography.Face("body"),"regular")
    -- O adaptador recusa papel desconhecido (nome de arquivo não é mais aceito).
    local r=t.surfaces.renderer(n); local object=r.parent:CreateFontString()
    local ok,fault=n.DiagnosticAPI.Try(n.FontAPI.Apply,object,"NotoSans-Regular",18)
    equal(ok,false); assert(fault.message:find("font_unavailable",1,true))
    roles[1].face="corrompido"; equal(n.Typography.Roles()[1].face,"bold")
end)

test("tipografia rejeita parâmetros inválidos sem consultar APIs globais",function()
    local n=t.core()
    for _,value in ipairs({0,-1,math.huge,0/0,"1080",false}) do equal(n.Typography.Build(value,1),nil); equal(n.Typography.Build(1080,value),nil) end
    for _,value in ipairs({79,141,102,math.huge,0/0,"100",false}) do equal(n.Typography.Build(1080,1,value),nil) end
end)

test("adaptador segue PixelUtil e tamanho físico não depende da largura ou escalaUI",function()
    local n=t.core(); local r=t.surfaces.renderer(n)
    for _,size in ipairs(resolutions) do for _,scale in ipairs(scales) do
        viewport(r,size,scale)
        near(r.parent:GetEffectiveScale(),scale*768/size[2])
        local p=n.FontAPI.Scale(100)
        equal(p.physicalHeight,size[2]); near(p.pixelsPerUIUnit,scale)
        near(p.body*scale,math.max(3+size[2]/72,size[2]*.52*32/1080))
    end end
    local secret={}; r.env.issecretvalue=function(value) return value==secret end
    r.env.GetPhysicalScreenSize=function() return 3440,secret end
    local ok,fault=n.DiagnosticAPI.Try(n.FontAPI.Scale,100)
    equal(ok,false); assert(fault.message:find("restricted_font_result",1,true))
end)

test("textSize migra por campo valida passos e restaura somente campos do livro",function()
    local n=t.core(); local saved={schemaVersion=1,minimapAngle=37,theme="horde",extension="guardar"}
    local settings,root,repaired=n.Settings.Open(saved); equal(root,saved); equal(#repaired,0); equal(root.textSize,100)
    -- 0.19.0: faixa do mockup, 85–130.
    for value=85,130,5 do assert(settings.Set("textSize",value)); equal(settings.Read("textSize"),value) end
    for _,value in ipairs({80,84,135,140,101,87.5,"100",false,0/0}) do equal(settings.Set("textSize",value),nil); equal(root.textSize,130) end
    local _,restored=n.Settings.Open(t.roundtrip(root)); equal(restored.textSize,130)
    local spec=n.ConfigurationCatalog.Option("general","textSize")
    equal(spec.kind,"slider"); equal(spec.soon,false); equal(spec.field,"textSize")
    settings.Reset(n.ConfigurationCatalog.Fields()); equal(root.textSize,100); equal(root.minimapAngle,37); equal(root.extension,"guardar")
    root.textSize=103; local _,_,issues=n.Settings.Open(root); equal(#issues,1); equal(issues[1],"textSize"); equal(root.textSize,100)
end)

test("slider do livro altera o próprio texto sem fechar e Restaurar padrões inclui tamanho",function()
    local s=t.configuration.scene(); local root=s.open(); local originalFrame=root
    local control=assert(s.control("textSize","Slider")); equal(control.minimum,85); equal(control.maximum,130); equal(control.step,5)
    for _,percent in ipairs({85,100,130}) do
        control:SetValue(percent)
        equal(s.root.textSize,percent); equal(s.frame(),originalFrame); equal(s.n.ConfigurationUI.IsOpen(),true)
        equal(control.output.text,percent.."%")
        near(s.region("Tamanho do texto").size,s.n.FontAPI.Scale(percent).body)
    end
    -- 0.19.0: Restaurar padrões aplica direto, sem confirmação.
    s.root.minimapAngle=19; s.select("Restaurar padrões")
    equal(s.root.textSize,100); equal(s.root.minimapAngle,19); equal(s.frame(),root); equal(#s.records,0)
    s.n.ConfigurationUI.Close()
end)

test("livro acomoda papéis e controles nos extremos em cinco resoluções e escalas",function()
    for _,size in ipairs(resolutions) do for _,scale in ipairs(scales) do for _,percent in ipairs(percentages) do
        local s=t.configuration.scene(); viewport(s.r,size,scale); s.settings.Set("textSize",percent)
        local root=s.open()
        local line=lineLimit(s.r,s.n,s.n.FontAPI.Scale(percent).note)
        for _,chapter in ipairs({"Geral","Diálogo","Câmera e interface","Identidade de RP","Diário","Sobre"}) do
            s.select(chapter); readable(s.r,root,scale)
            for _,region in ipairs(s.r.regions) do
                if region.text and region.text:find("Mostra o livro",1,true) and inView(region,root) then
                    -- 0.19.0: a descrição ocupa a coluna de texto da linha (.nb-row .txt, flex 1), sem medida própria.
                    assert(region.width<=region.parent.width+.01,"descrição ultrapassa a linha")
                end
                if region.text=="VII" and inView(region,root) then
                    assert(region.width>=region:GetUnboundedStringWidth())
                    assert(-region.points[1][5]+region.height<=region.parent.height)
                end
            end
            -- Rodapé da Tela 2: Concluir à direita de Restaurar na mesma linha ou, sem espaço, na linha de baixo.
            local close=assert(s.button("Concluir")); local restore=assert(s.button("Restaurar padrões"))
            if close.points[1][5]==restore.points[1][5] then assert(restore.points[1][4]+restore.width<=close.points[1][4])
            else assert(-close.points[1][5]>=-restore.points[1][5]+restore.height) end
            assert(-close.points[1][5]+close.height<=close.parent.height+.01)
        end
        equal(#s.records,0); s.n.ConfigurationUI.Close()
    end end end
end)

test("conversa usa os mesmos papéis e opções permanecem dentro da barra em80 a140",function()
    for _,size in ipairs(resolutions) do for _,scale in ipairs(scales) do for _,percent in ipairs(percentages) do
        local s=t.parchment.conversationScene(16); viewport(s.r,size,scale)
        local model=assert(s.n.Conversation.Build(s.source)); s.n.Conversation.Configure(model,{textSize=percent})
        assert(s.view.Show(model)); s.view.Complete(); local root=s.r.frames[1]; finish(root)
        readable(s.r,root,scale)
        local options=s.r.frames[4]; assert(options.points[1][5]>=0)
        assert(options.points[1][5]+options.height<=s.r.parent.height*.38)
        local p=s.n.FontAPI.Scale(percent); local found=false
        for _,region in ipairs(s.r.regions) do
            if region.text==s.source.options[1].text and inView(region,root) then near(region.size,p.body); found=true end
            if region.text=="1" and inView(region,root) then near(region.size,p.note); near(region.width,p.note*1.6) end
        end
        assert(found); s.view.Hide()
    end end end
end)

test("pergaminho mede textos maiores e conserva rodapé nos três momentos em80 a140",function()
    for _,moment in ipairs({"OFFER","PROGRESS","COMPLETE"}) do
        for _,size in ipairs(resolutions) do for _,scale in ipairs(scales) do for _,percent in ipairs(percentages) do
            local s=t.parchment.scene(moment); viewport(s.r,size,scale); s.preferences={textSize=percent}
            s.source.quest.title="PROCURA-SE: Tiago Ciríaco e os guardiões da estrada de Elwynn"
            local field=moment=="OFFER" and "description" or moment=="PROGRESS" and "progressText" or "rewardText"
            s.source.quest[field]=string.rep("As memórias de Azeroth acompanham cada passo da jornada. ",70)
            s.c.Refresh(); s.c.Complete(); if moment=="COMPLETE" then s.c.Choose(2) end
            finish(s.root()); equal(s.reports,0); readable(s.r,s.root(),scale)
            local p=s.n.FontAPI.Scale(percent); near(s.text(s.source.quest.title).size,p.title)
            local line=lineLimit(s.r,s.n,p.body)
            for _,region in ipairs(s.r.regions) do
                if region.text and region.text:find("memórias de Azeroth",1,true) and inView(region,s.root()) then
                    assert(region.width<=line+.01,"parágrafo ultrapassa a medida de leitura")
                end
            end
            local button=assert(s.button(moment=="OFFER" and "Aceitar" or moment=="PROGRESS" and "Continuar" or "Concluir"))
            local footer,paper=button.parent,button.parent.parent
            near(paper.parent.height,paper.height); assert(button.points[1][5]+button.height<=footer.height)
            near(button.label.size,p.heading)
            local scroll
            for _,frame in ipairs(s.r.frames) do if frame.parent==paper and frame.kind=="ScrollFrame" then scroll=frame end end
            assert(scroll and scroll:GetVerticalScrollRange()>0)
            scroll.scripts.OnMouseWheel(scroll,-9999); equal(scroll.scroll,scroll:GetVerticalScrollRange())
            s.c.Close()
        end end end
    end
end)

test("alterar tamanho durante fala mantém prefixo animação rolagem e recompensa",function()
    local s=t.parchment.scene("COMPLETE"); viewport(s.r,{3440,1440},.8); s.preferences={textSize=100}
    s.source.quest.rewardText=string.rep("Você trouxe os nomes que a cidade havia perdido. ",70)
    s.c.Refresh(); s.c.Choose(2); local root=s.root(); root.scripts.OnUpdate(root,.2)
    local prefix={}
    for _,region in ipairs(s.r.regions) do if inView(region,root) and region.text then prefix[region]=region.text end end
    local button=s.button("Concluir"); local paper=button.parent.parent
    local ratio=paper.parent.height/paper.height; local update=root.scripts.OnUpdate
    for _,percent in ipairs({140,80,100}) do
        s.preferences.textSize=percent; s.c.Configure()
        equal(root.scripts.OnUpdate,update); near(paper.parent.height/paper.height,ratio)
        equal(button.enabled,true); near(button.label.size,s.n.FontAPI.Scale(percent).heading)
        -- Full paper text can rewrap; the typewriter's visible prefix cannot restart.
        for region,text in pairs(prefix) do
            if text~="" and s.source.quest.rewardText:sub(1,#text)==text and #text<30 then equal(region.text,text) end
        end
    end
    equal(s.reports,0); s.c.Close()
end)

test("composição observa textSize sem capturar evento e restauração propaga na hora",function()
    local c=t.client(); local cinema=t.surfaces.wire(c); local callbacks,shown,confirm
    c.namespace.ConfigurationView.New=function(value)
        callbacks=value
        return {IsOpen=function() return shown end,Open=function() shown=true end,Hide=function() shown=false end,
            Render=function() return true end,Confirm=function(callback) confirm=callback end}
    end
    c.start(); c.fire("GOSSIP_SHOW"); c.flush(); local before=t.serialize(c.saved())
    c.command("config"); callbacks.Write("textSize",130)
    equal(cinema.view.textSize,130); equal(shown,true); equal(c.settings().textSize,130)
    -- 0.19.0: Restaurar padrões não pede confirmação (o carimbo avisa).
    assert(callbacks.Reset()); equal(confirm,nil)
    equal(c.settings().textSize,100); equal(cinema.view.textSize,100); equal(shown,true)
    equal(t.serialize(c.saved()),before)
end)

test("brasão ícone de item e interruptor acompanham texto sem escalar a janela",function()
    local s=t.parchment.conversationScene(); viewport(s.r,{3440,1440},.8)
    local model=assert(s.n.Conversation.Build(s.source)); s.n.Conversation.Configure(model,{textSize=80})
    assert(s.view.Show(model)); s.view.Complete(); finish(s.r.frames[1])
    local crest
    -- O brasão é a textura com um dos FileDataID declarados (a máscara redonda só vale nos redondos).
    local crests={}; for _,entry in ipairs(s.n.DialogueThemes.Crests()) do crests[entry.crest]=true end
    for _,region in ipairs(s.r.regions) do if crests[region.texture] and region.width then crest=region end end
    assert(crest); local before=crest.width; local windowWidth=s.r.frames[1]:GetWidth()
    s.view.Configure({textSize=140}); near(crest.width/before,140/80); equal(s.r.frames[1]:GetWidth(),windowWidth); s.view.Hide()
    s=t.parchment.scene("COMPLETE"); viewport(s.r,{3440,1440},.8); s.preferences={textSize=80}
    s.c.Refresh(); local icon
    for _,frame in ipairs(s.r.frames) do if frame.item and frame.icon then icon=frame.icon end end
    assert(icon); before=icon.width; s.preferences.textSize=140; s.c.Configure(); near(icon.width/before,140/80); s.c.Close()
    -- Livro: o interruptor mede 54×26 em px do mockup (regra k); só o texto acompanha o tamanho.
    s=t.configuration.scene(); viewport(s.r,{3440,1440},.8); s.settings.Set("textSize",85); s.open()
    local toggle=assert(s.control("minimap","Button")); before=toggle.wax.width
    local title=toggle.parent.title.size
    s.settings.Set("textSize",130); near(toggle.wax.width/before,1); near(toggle.parent.title.size/title,130/85)
    equal(toggle.enabled,true); s.n.ConfigurationUI.Close()
end)

-- 0.54.0 (REGRA OBRIGATÓRIA de 19/12/2026): o corpo da escala nunca fica abaixo do corpo do Menu, em toda altura física
-- e em todo "Tamanho do texto"; o piso de 13 px vale para todos os papéis.
test("tipografia: corpo da escala nunca abaixo do corpo do Menu e piso de 13 px em todos os papéis",function()
    local T=t.core().Typography
    near(T.MenuBody(1080,100),16.64); near(T.MenuBody(2160,100),33.28)
    for _,height in ipairs({720,1080,1440,1600,2160}) do
        for _,percent in ipairs({85,90,100,115,130}) do
            local body,menu=T.PhysicalBody(height,percent),T.MenuBody(height,percent)
            assert(body>=menu-1e-9,string.format("%d px · %d%%: corpo %.2f < Menu %.2f",height,percent,body,menu))
            local built=T.Build(height,height/768,percent)
            for _,spec in ipairs(T.Roles()) do
                assert(built[spec.role]*built.pixelsPerUIUnit>=T.MINIMUM-1e-9,spec.role.." abaixo do piso em "..height.." px")
            end
        end
    end
end)

-- 0.55.0 (REGRA OBRIGATÓRIA de 19/12/2026): Menu, menu de contexto e minimapa passam pelo piso físico; controles pequenos
-- ganham área de clique em volta sem mudar o desenho; text_floor aprova cena sem texto e cobra o corpo só com texto.
test("legibilidade fora das janelas: piso físico, área de clique além do desenho e text_floor sem texto",function()
    local n=t.core(); local r=t.surfaces.renderer(n)
    viewport(r,{1920,1080},1); r.simulateEffectiveScale=768/1080
    local small=r.parent:CreateFontString(); local scaled=r.env.CreateFrame("Frame",nil,r.parent); scaled:SetScale(.6)
    local inside=scaled:CreateFontString()
    near(n.FontAPI.Floor(small,10),13); near(n.FontAPI.Floor(small,20),20)
    near(n.FontAPI.Floor(inside,10),13/.6)
    -- Corpo físico de 1080p: 18 px; mínimo do clique 1,25 × corpo × Tamanho do texto.
    local T,S=n.Typography,n.SelfTest
    for _,percent in ipairs({85,100,130}) do
        local need=T.PhysicalBody(1080,percent)*T.CLICK
        local b=r.env.CreateFrame("Button",nil,r.parent)
        local side=n.FontAPI.HitArea(b,10,8,percent)
        near(side,need)
        near(S.ClickSide(10,8,b:GetHitRectInsets()),need)
        -- Já grande o bastante: nenhuma margem.
        local big=r.env.CreateFrame("Button",nil,r.parent)
        n.FontAPI.HitArea(big,need+5,need+1,percent)
        local l,rr,tp,bt=big:GetHitRectInsets(); equal(l+rr+tp+bt,0)
        -- No quadro escalado, a margem compensa a escala.
        local tiny=r.env.CreateFrame("Button",nil,scaled)
        near(n.FontAPI.HitArea(tiny,10,10,percent)*.6,need)
    end
    equal(S.TextFloor(0,0,18,16.64),true); equal(S.TextFloor(0,0,10,16.64),true)
    equal(S.TextFloor(4,1,18,16.64),false); equal(S.TextFloor(4,0,15,16.64),false); equal(S.TextFloor(4,0,18,16.64),true)
end)
