local t=...
local equal,scene,hunter=t.equal,t.pet.scene,t.pet.hunter
local function noop() end
local DRUID={5487,768,783,24858,114282,165962}
local function forms(count)
    local list={}
    for i=1,count do list[i]={texture=132000+i,spell=DRUID[i] or 9000+i,active=i==1} end
    return list
end
local function with(count,pet)
    return scene({before=function(s)
        s.forms=forms(count)
        if pet then s.pet=hunter() end
        for i=1,10 do s.keys["SHAPESHIFTBUTTON"..i]={"CTRL-F"..i} end
    end})
end
local function shown(s)
    local list={}
    for name,shape in pairs(s.stance.shapes) do if shape.host:IsShown() then list[#list+1]=name end end
    table.sort(list)
    return table.concat(list,",")
end
-- Lugar e tamanho de todo quadro protegido: nada pode mudar durante a luta.
local function places(s,petOnly)
    local list,text={},{}
    if not petOnly then s.stances.Frames(list) end
    s.ui.Frames(list)
    for i,f in ipairs(list) do
        local p=f.points and f.points[1]
        if p then text[#text+1]=table.concat({i,tostring(p[4]),tostring(p[5]),f:GetWidth(),f:GetHeight()},"|") end
    end
    local block=s.bars.Block()
    return table.concat(text,"\n").."|"..block.left.."|"..block.top.."|"..block.width
end
-- Traço sem vão: toda ponta de linha encosta num canto, e nenhuma linha foi cortada por falta de espaço.
local function closed(stroke,label)
    local boxes={}
    for _,kind in ipairs({"corner","hollow"}) do
        for _,part in ipairs(stroke[kind]) do
            if part:IsShown() then
                local p=part.points[1]
                boxes[#boxes+1]={p[4],-p[5],p[4]+part:GetWidth(),-p[5]+part:GetHeight()}
            end
        end
    end
    local function touches(x,y)
        for _,b in ipairs(boxes) do
            if x>=b[1]-.02 and x<=b[3]+.02 and y>=b[2]-.02 and y<=b[4]+.02 then return true end
        end
    end
    for i,part in ipairs(stroke.line) do
        if part:IsShown() then
            local p=part.points[1]
            local x,y,w,h=p[4],-p[5],part:GetWidth(),part:GetHeight()
            assert(w>0 and h>0,label..": traço "..i.." sem comprimento")
            if w>h then assert(touches(x,y) and touches(x+w,y),label..": vão no traço "..i)
            else assert(touches(x,y) and touches(x,y+h),label..": vão no traço "..i) end
        end
    end
end

t.test("barra de posturas: uma, três e seis posturas, com e sem mascote",function()
    for _,count in ipairs({1,3,6}) do
        for _,pet in ipairs({false,true}) do
            local label=count.." posturas, mascote "..tostring(pet)
            local s=with(count,pet)
            s.clean()
            local view,block=s.stance,s.bars.Block()
            assert(view.tab:IsVisible(),label)
            equal(shown(s),pet and "both" or "solo")
            equal(s.view.tab:IsVisible(),pet)
            for i,b in ipairs(view.row.buttons) do
                equal(b.frame:IsShown(),i<=count)
                equal(b.frame.template,"SecureActionButtonTemplate"); equal(b.frame:GetAttribute("type"),"spell")
                equal(b.frame:GetAttribute("spell"),i<=count and DRUID[i] or nil)
                if i<=count then
                    equal(b.icon:GetTexture(),132000+i); equal(b.key:GetText(),"CF"..i)
                    assert(select(2,b.key:GetFont())>=s.n.FontAPI.Scale(100).minimum-.001)
                end
            end
            -- Aba rente à esquerda, a do mascote rente à direita, sem uma passar por cima da outra.
            local stance,mascot=block.stance,block.pet
            equal(stance.left,0); equal(stance.count,count); equal(mascot.right,block.width)
            assert(mascot.left+.5*mascot.unit-(stance.inset+stance.width)>=1.1*stance.unit-.01,label..": bandejas juntas")
            assert(view.tab.points[1][4]+view.tab:GetWidth()<=s.view.tab.points[1][4]+.01,label..": abas sobrepostas")
            equal(stance.top,mascot.top)
            -- A linha Mascote mede as duas barras.
            equal(view.row.buttons[1].frame:GetWidth(),s.view.row.buttons[1].frame:GetWidth())
            for name,shape in pairs(view.shapes) do
                closed(shape.edge,label..", "..name); closed(shape.seam,label..", costura "..name)
                equal(#shape.steps,({none=1,solo=2,both=stance.joined and 1 or 3})[name])
            end
            -- O contorno estático e a arte própria do mascote ficam desligados.
            assert(not s.dock.leather.c[1]:IsShown() and not s.dock.gem:IsShown() and not s.view.art:IsShown() and not s.view.lidArt:IsShown())
            assert(s.bars.SecureFields())
        end
    end
end)

t.test("barra de posturas: sem posturas o bloco é idêntico ao da barra de mascote sozinha",function()
    for _,pet in ipairs({false,true}) do
        local s=with(0,pet)
        s.clean()
        assert(s.stances.Surface()==nil and not s.stance.tab:IsShown() and shown(s)=="")
        local block=s.bars.Block()
        equal(block.stance,nil); equal(block.pet.left,(block.width-block.pet.span)/2)
        assert(s.view.art:IsShown() and s.dock.gem:IsShown())
        local before=places(s,true)
        s.settings.Set("stanceBar","off"); equal(places(s,true),before)
        -- Aprender a primeira postura abre a aba. Perder todas fecha o contorno e devolve a largura.
        s.settings.Set("stanceBar","on")
        s.forms=forms(3); s.shift("UPDATE_SHAPESHIFT_FORMS")
        assert(s.stance.tab:IsShown()); equal(shown(s),pet and "both" or "solo")
        s.forms={}; s.shift("UPDATE_SHAPESHIFT_FORMS")
        assert(not s.stance.tab:IsShown() and shown(s)==""); equal(places(s,true),before)
        assert(s.view.art:IsShown() and s.dock.gem:IsShown())
        s.clean()
    end
end)

t.test("barra de posturas: nada muda de lugar quando o mascote surge ou morre em combate",function()
    for _,count in ipairs({1,3,6}) do
        local s=with(count,false)
        local before=places(s)
        s.combat=true
        s.pet=hunter(); s.drive(); s.fire("UNIT_PET","player")
        equal(shown(s),"both"); assert(s.view.tab:IsShown() and s.stance.tab:IsShown()); equal(places(s),before)
        s.pet.dead=true; s.drive(); equal(shown(s),"solo"); equal(places(s),before)
        s.pet.dead=nil; s.drive(); equal(shown(s),"both")
        s.pet={exists=false}; s.drive(); equal(shown(s),"solo")
        -- A postura ativa e a disponibilidade mudam só texturas.
        s.forms[1].active=false; if s.forms[2] then s.forms[2].active=true end
        for _,event in ipairs({"UPDATE_SHAPESHIFT_FORM","UPDATE_SHAPESHIFT_FORMS","UPDATE_SHAPESHIFT_USABLE",
            "UPDATE_SHAPESHIFT_COOLDOWN","SPELLS_CHANGED"}) do s.shift(event) end
        equal(s.stance.row.buttons[1].bar:IsShown(),false)
        if s.forms[2] then assert(s.stance.row.buttons[2].bar:IsShown()) end
        equal(places(s),before)
        s.clean()
    end
end)

t.test("barra de posturas: troca de especialização, talento e forma, dentro e fora de combate",function()
    local s=with(3,false)
    local b=s.stance.row.buttons
    -- Fora de combate: outra magia no mesmo lugar e outra quantidade.
    s.forms[2]={texture=5,spell=197625}; s.shift("UPDATE_SHAPESHIFT_FORMS")
    equal(b[2].frame:GetAttribute("spell"),197625)
    s.forms=forms(6); s.shift("SPELLS_CHANGED")
    equal(s.bars.Block().stance.count,6); assert(b[6].frame:IsShown()); equal(b[6].frame:GetAttribute("spell"),DRUID[6])
    -- Em combate: nem quadro nem atributo muda. O desenho novo espera o fim da luta.
    s.combat=true
    local before=places(s)
    s.forms={{texture=7,spell=386164,active=true},{texture=8,spell=386208}}
    s.shift("UPDATE_SHAPESHIFT_FORMS")
    equal(places(s),before); equal(b[1].frame:GetAttribute("spell"),5487); equal(b[1].icon:GetTexture(),7)
    assert(b[6].frame:IsShown() and not b[6].icon:IsShown() and s.stances.State().stale and s.bars.Surface().pending)
    s.settings.Set("stanceBar","off"); assert(s.stance.tab:IsShown()); s.settings.Set("stanceBar","on")
    s.clean()
    s.combat=false; s.main("PLAYER_REGEN_ENABLED"); s.shift("PLAYER_REGEN_ENABLED")
    equal(b[1].frame:GetAttribute("spell"),386164); equal(s.bars.Block().stance.count,2); assert(not b[3].frame:IsShown())
    assert(not s.stances.State().stale)
    s.clean()
end)

t.test("barra de posturas: veículo, controle e batalha mostram sempre um único contorno",function()
    local s=with(3,true)
    for _,state in ipairs({"vehicleui","overridebar","possessbar"}) do
        s.combat=true; s[state]=true; s.drive()
        assert(not s.stance.tab:IsShown() and shown(s)=="none",state)
        s[state]=false; s.drive(); equal(shown(s),"both"); s.combat=false
    end
    s.petbattle=true; s.drive(); assert(not s.stance.tab:IsVisible() and not s.stance.shapes.none.host:IsVisible()); s.petbattle=false
    for mask=0,63 do
        local function bit(i) return math.floor(mask/2^i)%2==1 end
        s.petbattle,s.vehicleui,s.overridebar,s.possessbar=bit(0),bit(1),bit(2),bit(3)
        s.pet.exists,s.pet.dead=bit(4),bit(5)
        local total=0
        for _,rule in pairs(s.stances.RULES) do if s.eval(rule)=="show" then total=total+1 end end
        equal(total,1)
        equal(s.eval(s.stances.TAB_RULE)=="show",s.eval(s.stances.RULES.none)~="show")
    end
    -- Com a barra de mascote oculta, o mascote não muda o contorno.
    for _,key in ipairs({"petbattle","vehicleui","overridebar","possessbar"}) do s[key]=false end
    s.pet=hunter(); s.settings.Set("petBar","off")
    equal(shown(s),"solo"); s.drive(); equal(shown(s),"solo"); equal(s.bars.Block().pet,nil)
    s.clean()
end)

t.test("barra de posturas: ativa, disponível, indisponível, em recarga e valores secretos",function()
    local s=with(4,false)
    local a,b,c,d=unpack(s.stance.row.buttons)
    s.forms[3].castable=false; s.forms[1].castable=false
    s.formCooldowns={[4]={50,8,1}}
    s.shift("UPDATE_SHAPESHIFT_USABLE"); s.shift("UPDATE_SHAPESHIFT_COOLDOWN")
    -- Cada estado tem uma pista que não é cor: barra embaixo, traço e segundos.
    assert(a.bar:IsShown() and a.inner[1]:IsShown() and not a.slash:IsShown() and not a.icon.desaturated)
    assert(not b.bar:IsShown() and not b.slash:IsShown() and not b.icon.desaturated)
    assert(c.slash:IsShown() and c.icon.desaturated and not c.bar:IsShown())
    equal(d.cd.duration,8); equal(b.cd.duration,nil)
    -- Secretos: estado e quantidade guardam o último valor público; a recarga usa a duração opaca.
    local hidden=t.pet.secret()
    s.combat=true
    s.forms[1].active,s.forms[3].castable,s.forms[2].texture,s.forms[2].spell=hidden,hidden,hidden,hidden
    s.formCount=hidden; s.formCooldowns={[2]={hidden,hidden,hidden}}
    s.shift("UPDATE_SHAPESHIFT_FORMS"); s.shift("UPDATE_SHAPESHIFT_COOLDOWN")
    assert(a.bar:IsShown() and c.slash:IsShown()); equal(b.icon:GetTexture(),132002); equal(b.cd.duration.id,768)
    equal(s.stance.count,4)
    s.clean()
end)

t.test("barra de posturas: as teclas continuam sendo as do jogo, com a barra à mostra ou oculta",function()
    local s=with(3,false)
    local b=s.stance.row.buttons[1]
    for i=1,10 do equal(s.bindings["CTRL-F"..i],nil) end
    s.keys.SHAPESHIFTBUTTON1={"ALT-CTRL-SHIFT-NUMPAD1"}; s.main("UPDATE_BINDINGS")
    local label=b.key
    local natural=label.GetStringWidth
    label.GetStringWidth=function() return 400 end
    s.stances.Refresh(); assert(b.cut); equal(label:GetWidth(),b.keyMax)
    label.GetStringWidth=natural
    b.frame.scripts.OnEnter(b.frame); equal(s.tip.form,1); equal(s.tip.key,"Tecla: ALT-CTRL-SHIFT-NUMPAD1")
    b.frame.scripts.OnLeave(b.frame); equal(s.tip.form,nil)
    s.settings.Set("stanceBar","off")
    assert(not s.stance.tab:IsShown() and shown(s)=="" and s.bars.Block().stance==nil)
    -- Ocultar não devolve a barra do jogo nem toca nas teclas.
    assert(s.n.NativeStance.Active())
    for i=1,10 do equal(s.bindings["CTRL-F"..i],nil) end
    s.settings.Set("stanceBar","on"); assert(s.stance.tab:IsShown())
    s.clean()
end)

t.test("barra de posturas: a barra do jogo sai por inteiro e volta pelas mãos do jogo",function()
    local s=with(3,false)
    local native=s.stanceNative
    assert(s.n.NativeStance.Active() and not native.up:IsShown() and not native.mouse and not next(native.live))
    local issues={}; s.n.NativeStance.Audit(noop,issues); equal(#issues,0)
    native.live.UPDATE_SHAPESHIFT_COOLDOWN=true; s.n.NativeStance.Audit(noop,issues); equal(#issues,1)
    native.live.UPDATE_SHAPESHIFT_COOLDOWN=nil
    for _=1,2 do
        s.combat=true; s.settings.Set("actionBarsEnabled",false); assert(s.n.NativeStance.Active()); s.combat=false
        s.main("PLAYER_REGEN_ENABLED")
        -- Ela volta dentro de um quadro oculto. OnShow dela só roda quando o gerenciador do jogo o abre.
        assert(not s.n.NativeStance.Active() and not native.up:IsShown() and native.shownBy==nil)
        assert(native.mouse and native.live.UPDATE_SHAPESHIFT_COOLDOWN)
        assert(s.stances.Off() and s.bars.Off() and shown(s)=="")
        s.combat=true; s.drive(); s.combat=false
        assert(native.up:IsShown()); equal(native.shownBy,"jogo")
        s.settings.Set("actionBarsEnabled",true)
        assert(s.n.NativeStance.Active() and not native.up:IsShown() and s.stance.tab:IsShown())
    end
    s.clean()
end)

t.test("linha Mascote: escala, espaço, teclas, vazios e esmaecer valem para as duas barras",function()
    local s=with(3,true)
    local stance,pet=s.stance.row,s.view.row
    local scale=s.n.FontAPI.Scale(100)
    local number,click=scale.number*2.1,scale.body*s.n.Typography.CLICK
    local normal=pet.buttons[1].frame:GetWidth()
    equal(s.bars.RowFloor(),nil)
    s.settings.Set("petRowScale",130); assert(math.abs(pet.buttons[1].frame:GetWidth()-normal*1.3)<.01)
    equal(stance.buttons[1].frame:GetWidth(),pet.buttons[1].frame:GetWidth())
    -- O botão para no piso da tecla. Sem teclas, para na área de clique.
    s.settings.Set("petRowScale",70)
    for _,row in ipairs({stance,pet}) do assert(row.buttons[1].frame:GetWidth()>=number-.01) end
    s.settings.Set("textSize",130)
    local big=s.n.FontAPI.Scale(130)
    assert(pet.buttons[1].frame:GetWidth()>=big.number*2.1-.01)
    assert(s.bars.RowFloor():find("Desligue Teclas",1,true))
    s.settings.Set("petRowKeys",false)
    assert(pet.buttons[1].frame:GetWidth()>=big.body*s.n.Typography.CLICK-.01)
    equal(pet.buttons[1].key:GetText(),""); equal(stance.buttons[1].key:GetText(),"")
    if s.bars.RowFloor() then assert(s.bars.RowFloor():find("área de clique",1,true)) end
    s.settings.Apply({textSize=100,petRowScale=100,petRowKeys=true})
    equal(pet.buttons[1].frame:GetWidth(),normal); equal(stance.buttons[1].key:GetText(),"CF1")
    local function gap(row) return row.buttons[2].frame.points[1][4]-row.buttons[1].frame.points[1][4]-row.buttons[1].frame:GetWidth() end
    local usual=gap(pet)
    s.settings.Set("petRowGap",200); assert(math.abs(gap(pet)-2*usual)<.01 and math.abs(gap(stance)-2*usual)<.01)
    s.settings.Set("petRowGap",0); assert(math.abs(gap(pet))<.01 and math.abs(gap(stance))<.01)
    s.settings.Set("petRowGap",100)
    -- Vazios: ocultar guarda o lugar.
    local empty=pet.buttons[9]
    local place=empty.frame.points[1][4]
    assert(not empty.grid:IsShown()); s.settings.Set("petRowEmpty","show"); assert(empty.grid:IsShown()); equal(empty.frame.points[1][4],place)
    -- Extremos em qualquer texto e largura de tela: as abas cabem no bloco e o bloco na tela.
    for _,size in ipairs({85,130}) do for _,wide in ipairs({0,300}) do for _,zoom in ipairs({70,130}) do
        s.forms=forms(10); s.shift("UPDATE_SHAPESHIFT_FORMS")
        s.settings.Apply({textSize=size,petRowGap=wide,petRowScale=zoom,actionRows="1",actionRow1Scale=70,actionRow1Gap=0})
        local block=s.bars.Block()
        assert(block.stance.inset+block.stance.width<=block.pet.left+.5*block.pet.unit+.01,"bandejas sobrepostas")
        assert(block.pet.right<=block.width+.01 and block.width<=1920 and block.left>=0,"bloco fora da tela")
        for name,shape in pairs(s.stance.shapes) do closed(shape.edge,name) end
    end end end
    s.clean()
end)

t.test("linha Mascote: Vazios lê o Modo de Edição uma vez por perfil e nenhum perfil perde valor",function()
    local function migrate(always)
        local s=scene({before=function(s)
            s.always=always; s.pet=hunter()
        end})
        return s
    end
    for _,always in ipairs({true,false}) do
        local s=migrate(always)
        equal(s.settings.Read("petRowEmpty"),always and "show" or "hide"); equal(s.settings.Read("petEmptyRead"),true)
        equal(s.reads,1)
        -- Depois da leitura vale a escolha no NerdWow.
        s.always=not always; s.main("EDIT_MODE_LAYOUTS_UPDATED")
        equal(s.settings.Read("petRowEmpty"),always and "show" or "hide"); equal(s.reads,1)
        s.clean()
    end
    -- Barra do jogo ainda sem dados: a leitura espera, sem gravar um palpite.
    local s=scene({before=function(s) s.always=true; s.uninitialized=true end})
    equal(s.settings.Read("petEmptyRead"),false)
    s.uninitialized=nil; s.main("EDIT_MODE_LAYOUTS_UPDATED")
    equal(s.settings.Read("petRowEmpty"),"show"); equal(s.settings.Read("petEmptyRead"),true)
end)

t.test("barra de posturas: contorno com as janelas do jogador e do alvo em alturas diferentes",function()
    local function window(side,offset)
        return function(block)
            local width=block.side*8
            return {left=side=="left" and block.left-width or block.left+block.width,top=block.top+offset,width=width,height=block.height-offset}
        end
    end
    for _,case in ipairs({{0,0},{60,60},{-60,-60},{-60,40},{40,-60},{8,-8},{-200,-200},{-90,-100}}) do
        for _,count in ipairs({1,3,6}) do
            local s=scene({player=window("left",case[1]),target=window("right",case[2]),before=function(s) s.forms=forms(count); s.pet=hunter() end})
            s.clean()
            local block=s.bars.Block()
            for name,shape in pairs(s.stance.shapes) do
                local label=case[1].."/"..case[2]..", "..count..", "..name
                closed(shape.edge,label); closed(shape.seam,label..", costura")
                local steps=shape.steps
                assert(math.abs(steps[1].l+block.side*8)<.01 and math.abs(steps[#steps].r-block.width-block.side*8)<.01,label)
                for i=2,#steps do equal(steps[i].l,steps[i-1].r); assert(steps[i].t~=steps[i-1].t,label) end
            end
        end
    end
end)

t.test("barra de posturas: redesenhar com as mesmas medidas não traz de volta cantos ocultos do couro",function()
    local s=with(3,true)
    local function corners()
        local list={}
        for _,name in ipairs({"none","solo","both"}) do
            for _,leather in ipairs(s.stance.shapes[name].leather) do
                for _,part in ipairs(leather.c) do list[#list+1]=part:IsShown() and "1" or "0" end
            end
        end
        return table.concat(list)
    end
    local before=corners(); assert(before:find("0",1,true))
    s.bars.Layout(); equal(corners(),before)
    s.settings.Set("textSize",130); s.settings.Set("textSize",100); equal(corners(),before)
end)

t.test("barra de posturas: esmaecer alcança os três contornos, e Fixa mantém as duas barras",function()
    local s=with(3,false)
    s.n.UnitFrame={list={},Follow=noop}
    t.loadModule("Integration/CenterFade.lua",s.n,s.e)
    local F=s.n.CenterFade
    F.Initialize(s.settings)
    for _,case in ipairs({{"all",.25,.25},{"bars",.25,1},{"art",1,.25}}) do
        F.Preview(case[1])
        equal(s.stance.row.frame:GetAlpha(),case[2])
        for _,shape in pairs(s.stance.shapes) do equal(shape.art:GetAlpha(),case[3]) end
        s.combat=true; s.pet=hunter(); s.drive(); equal(s.stance.shapes.both.art:GetAlpha(),case[3])
        s.pet={exists=false}; s.drive(); s.combat=false
        F.Preview(nil); equal(s.stance.row.frame:GetAlpha(),1)
    end
    s.settings.Set("petRowFade","pin")
    F.Preview("all"); equal(s.stance.row.frame:GetAlpha(),1); equal(s.view.row.frame:GetAlpha(),1)
    equal(s.stance.shapes.solo.art:GetAlpha(),.25); F.Preview(nil)
end)

t.test("barra de posturas: amostra do autoteste, combate no meio e volta ao driver",function()
    local s=with(0,false)
    t.loadModule("Diagnostics/SelfTestFixtures.lua",s.n,s.e)
    local data=s.n.SelfTestFixtures.Stances(3)
    s.stances.UseFixture(data)
    assert(s.stance.tab:IsShown()); equal(shown(s),"solo"); equal(s.stance.count,3)
    data=s.n.SelfTestFixtures.Stances(6,true)
    s.stances.UseFixture(data); equal(shown(s),"both"); equal(s.stance.count,6)
    local b=s.stance.row.buttons
    assert(b[1].bar:IsShown() and b[6].slash:IsShown()); equal(b[5].seconds:GetText(),"8")
    s.combat=true; s.stances.UseFixture(nil); s.combat=false
    s.main("PLAYER_REGEN_ENABLED")
    assert(not s.stance.tab:IsShown() and shown(s)==""); equal(s.stances.State().mode,"hidden")
    s.clean()
end)

t.test("barra de posturas: uma falha dela não derruba as outras barras, e a sentinela acusa escrita insegura",function()
    local s=scene({before=function(s)
        s.forms=forms(3); s.pet=hunter()
        s.n.StanceBarUI.Build=function() error("falha simulada") end
    end})
    assert(s.bars.Surface() and s.bindings["1"]=="NerdWowAction1Key1" and s.view.tab:IsShown() and s.view.art:IsShown())
    assert(s.faults[1]:find("stance_bar_failed/Build",1,true))
    -- Controle negativo: campo lido por código seguro e mudança protegida em combate falham na hora.
    s=with(3,false)
    local f=s.stance.row.buttons[1].frame
    local ok,why=pcall(function() f.buttonType=true end); assert(not ok and why:find("campo lido por código seguro"))
    s.combat=true
    for _,change in ipairs({function() f:SetAttribute("spell",1) end,function() s.stance.tab:Hide() end,
        function() s.stance.shapes.solo.host:SetPoint("CENTER") end,function() s.stances.Apply(); f:Hide() end}) do
        ok,why=pcall(change); assert(not ok and why:find("mudança protegida em combate"))
    end
end)
