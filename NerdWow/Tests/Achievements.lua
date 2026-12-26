local t=...
local equal=t.equal
local function service()
    local s=t.configuration.mountScene(1280,720)
    local env,A=s.r.env,s.n.Achievements
    return s,env,A
end

t.test("conquistas: categorias dinâmicas, recompensas, evento agrupado e dois personagens",function()
    local s,e,A=service()
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Lua",faction="Alliance"},1)
    db.SetCharacter("b",{name="Sol",faction="Horde"},1)
    local guid,queue,handler,clock="a",{},nil,0
    s.n.AccountInventoryAPI.Me=function() return {guid=guid} end
    e.bit=bit
    e.ACHIEVEMENT_FLAGS_ACCOUNT=131072
    e.GetCategoryList=function() return {91,203} end
    e.GetCategoryInfo=function(id)
        if id==91 then return "Galeria",98 end
        if id==98 then return "Coleções",-1 end
        return "Aventuras",-1
    end
    e.GetCategoryNumAchievements=function(id) return id==91 and 1 or 6 end
    e.GetAchievementInfo=function(cat,i)
        local id=i and (cat==91 and 1 or i+1) or cat
        return id,"Prêmio "..id,5*id,id==2,nil,nil,nil,"Reúna itens",id==2 and 131072 or 0,123,
            id==6 and "Título: Luz" or "",false,guid=="b","NOME_A_IGNORAR",false
    end
    e.GetAchievementNumCriteria=function() return 1 end
    e.GetAchievementCriteriaInfo=function() return "Vitórias",1,guid=="b",guid=="b" and 10 or 3,10,"PRIVADO" end
    e.C_AchievementInfo={GetRewardItemID=function(id) if id>=2 and id<=5 then return id end end}
    e.C_MountJournal={GetMountFromItem=function(id) if id==2 then return 101 end end}
    e.C_PetJournal={GetPetInfoByItemID=function(id) return id==3 end}
    e.C_ToyBox={GetToyInfo=function(id) if id==4 then return 4 end end}
    e.C_TransmogCollection={GetItemInfo=function(link) if link=="item:5" then return 44 end end}
    e.InCombatLockdown=function() return false end
    e.debugprofilestop=function() clock=clock+.5; return clock end
    e.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
    s.n.DiagnosticAPI.Record=function(_,_,info) error(info.message) end
    local function drain() while #queue>0 do table.remove(queue,1)() end end
    A.Initialize(db); handler(nil,"PLAYER_ENTERING_WORLD"); drain()
    equal(#A.rows,6); equal(A.rows[1].category,"Galeria")
    for index,name in ipairs({"Montaria","Mascote","Brinquedo","Aparência","Título"}) do
        equal(A.rows[index+1].rewardKind,name)
    end
    A.ViewActive=function() return true end
    guid="b"; handler(nil,"CRITERIA_UPDATE"); handler(nil,"CRITERIA_UPDATE"); equal(#queue,1); drain()
    local chars=db.Characters()
    local m=A.rows[1]
    equal(A.Progress(m,chars[1]).values[1],4); assert(A.Progress(m,chars[2]).done)
    assert(A.Filter("@lua cat:galeria premio -raro",chars)(m))
    assert(not A.Filter("@sol",chars)(m))
    assert(not A.Filter("cat:outra",chars)(m))
    assert(not A.Filter("@lua",chars)(A.rows[2]))
    assert(not A.Filter("-premio",chars)(m))
    assert(A.Progress(A.rows[2],chars[1]).done)
    equal(A.Suggest("cat:ga",chars)[1],"cat:galeria")
    A.Track(m,chars[1]); assert(A.Tracked(m,chars[1])); assert(not A.Tracked(m,chars[2]))
    assert(db.Root().chars.a.achievementTracks)
    A.Track(m,chars[1]); assert(not db.Root().chars.a.achievementTracks)
    assert(not db.Root().chars.a.achievementProgress:find("PRIVADO"))
    local opened
    e.ShowAchievementFrameForAchievement=function(id) opened=id end
    A.Open(42); equal(opened,42)
end)

t.test("conquistas: CRITERIA_UPDATE a 60 Hz não reinicia o catálogo nem acumula trabalho",function()
    local s,e,A=service()
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Lua"},1)
    s.n.AccountInventoryAPI.Me=function() return {guid="a"} end
    local frame,cpu,scans,reads=0,0,0,0
    local due,callback,handler
    e.bit=bit; e.ACHIEVEMENT_FLAGS_ACCOUNT=131072
    e.GetCategoryList=function() scans=scans+1; return {1} end
    e.GetCategoryInfo=function() return "Missões",-1 end
    e.GetCategoryNumAchievements=function() return 400 end
    e.GetAchievementInfo=function(cat,i)
        cpu=cpu+.01
        local id=i or cat
        return id,"Nome",5,false,nil,nil,nil,"",0,123,id==21 and "Título: Lua" or "",false,false
    end
    e.GetAchievementNumCriteria=function() return 1 end
    e.GetAchievementCriteriaInfo=function(id)
        reads=reads+1; cpu=cpu+.02
        return "Objetivo",id<=20 and 27 or 0,false,0,1,nil,nil,id
    end
    e.C_AchievementInfo={GetRewardItemID=function() end}
    e.GetFramerate=function() return 60 end
    e.InCombatLockdown=function() return frame>=600 and frame<950 end
    e.debugprofilestop=function() cpu=cpu+.001; return cpu end
    e.C_Timer={After=function(delay,fn)
        assert(delay>0 and not callback)
        due,callback=frame+math.ceil(delay*60),fn
    end}
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
    s.n.DiagnosticAPI.Record=function(_,_,info) error(info.message) end
    A.Initialize(db); handler(nil,"PLAYER_ENTERING_WORLD")
    local costs={}
    for i=1,1800 do
        frame=i
        local before=cpu
        handler(nil,"CRITERIA_UPDATE")
        if i==949 then assert(not callback and reads==400,"deveria aguardar o fim do combate") end
        if i==950 then handler(nil,"PLAYER_REGEN_ENABLED") end
        if callback and due<=frame then
            local fn=callback; callback=nil; fn()
        end
        costs[i]=cpu-before
        if e.InCombatLockdown() then equal(costs[i],0) end
    end
    for start=1,1201,600 do
        local window,total={},0
        for i=start,start+599 do
            window[#window+1]=costs[i]; total=total+costs[i]
        end
        table.sort(window)
        assert(total/600<=.2 and window[570]<=2 and window[600]<=.5)
    end
    equal(scans,1); equal(#A.rows,21); equal(reads,440)
    A.Track(A.rows[21],db.Characters()[1])
    while callback do
        frame=due
        local fn=callback; callback=nil; fn()
    end
    equal(reads,461); equal(scans,1)
end)

-- CPU-067: no Retail 0.67.0, uma fatia de 0,35 ms custava 1,13 ms porque a chamada do jogo não é interrompida.
t.test("conquistas: repouso dentro do orçamento quando a chamada do jogo estoura a fatia",function()
    for _,fps in ipairs({30,38,60}) do
        local s,e,A=service()
        local db=s.n.AccountInventory.Open({})
        db.SetCharacter("a",{name="Lua"},1)
        s.n.AccountInventoryAPI.Me=function() return {guid="a"} end
        local frame,cpu,scans=0,0,0
        local due,callback,handler
        local reads,gained={},false
        e.bit=bit; e.ACHIEVEMENT_FLAGS_ACCOUNT=131072
        e.GetFramerate=function() return fps end
        e.GetCategoryList=function() scans=scans+1; return {1} end
        e.GetCategoryInfo=function() return "Missões",-1 end
        e.GetCategoryNumAchievements=function() return 300 end
        e.GetAchievementInfo=function(cat,i)
            local id=i or cat
            if not i then cpu=cpu+1.13; reads[id]=(reads[id] or 0)+1 end
            local done=gained and id==30
            return id,"Nome",5,done,nil,nil,nil,"",0,123,id>20 and id<=40 and "Título: Lua" or "",false,done
        end
        e.GetAchievementNumCriteria=function() return 1 end
        e.GetAchievementCriteriaInfo=function(id) return "Objetivo",id<=20 and 27 or 0,false,0,1,nil,nil,id end
        e.C_AchievementInfo={GetRewardItemID=function() end}
        e.InCombatLockdown=function() return false end
        e.debugprofilestop=function() cpu=cpu+.001; return cpu end
        e.C_Timer={After=function(delay,fn) assert(not callback); due,callback=frame+math.ceil(delay*fps),fn end}
        e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
        s.n.DiagnosticAPI.Record=function(_,_,info) error(info.message) end
        local function run(seconds)
            local before=cpu
            for _=1,seconds*fps do
                frame=frame+1
                handler(nil,"CRITERIA_UPDATE")
                if callback and due<=frame then local fn=callback; callback=nil; fn() end
            end
            return (cpu-before)/(seconds*fps)
        end
        A.Initialize(db); handler(nil,"PLAYER_ENTERING_WORLD")
        local mean=run(10)
        assert(mean<=.08,fps.." fps: esperado <= 0,08 ms, observado "..mean)
        handler(nil,"RECEIVED_ACHIEVEMENT_LIST")
        -- Uma janela à espera do catálogo volta ao ritmo rápido.
        local waiting=true
        A.Demand(function() return waiting end)
        assert(run(5)>mean*1.5,"a janela aberta deveria acelerar a descoberta")
        run(60); waiting=false
        equal(scans,1); equal(#A.rows,40)
        assert(run(10)<=.08)
        run(300)
        -- A lista recebida durante a descoberta relê o catálogo filtrado. Os descartados não voltam.
        equal(reads[30],2); equal(reads[31],2); equal(reads[300],1)
        gained=true
        handler(nil,"ACHIEVEMENT_EARNED",30); run(60)
        equal(reads[30],3); equal(reads[31],2); equal(scans,1)
        for _,m in ipairs(A.rows) do if m.achievement==30 then assert(m.owned) end end
    end
end)

t.test("conquistas: lista recebida durante uma descoberta vazia repete a descoberta uma vez",function()
    local s,e,A=service()
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Lua"},1)
    s.n.AccountInventoryAPI.Me=function() return {guid="a"} end
    local queue,handler,scans,cpu={},nil,0,0
    e.bit=bit; e.ACHIEVEMENT_FLAGS_ACCOUNT=131072
    e.GetCategoryList=function() scans=scans+1; return {1,2} end
    e.GetCategoryInfo=function() return "Missões",-1 end
    e.GetCategoryNumAchievements=function() return 1 end
    e.GetAchievementInfo=function()
        if scans<2 then return end
        return 7,"Nome",5,false,nil,nil,nil,"",0,123,"Título: Lua",false,false
    end
    e.GetAchievementNumCriteria=function() return 0 end
    e.GetAchievementCriteriaInfo=function() end
    e.C_AchievementInfo={GetRewardItemID=function() end}
    e.InCombatLockdown=function() return false end
    e.debugprofilestop=function() cpu=cpu+.5; return cpu end
    e.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    e.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) handler=fn end} end
    s.n.DiagnosticAPI.Record=function(_,_,info) error(info.message) end
    A.Initialize(db); handler(nil,"PLAYER_ENTERING_WORLD")
    while scans==0 do table.remove(queue,1)() end
    equal(#queue,1)
    handler(nil,"RECEIVED_ACHIEVEMENT_LIST")
    for _=1,200 do if #queue==0 then break end; table.remove(queue,1)() end
    equal(#queue,0); equal(scans,2); equal(#A.rows,1)
end)

t.test("conquistas: 60 personagens, 1000 individuais, 500 de conta, 20 rastreadas por personagem",function()
    local _,_,A=service()
    local individual,shared,tracked={},{},{}
    for i=1,1000 do
        individual[1000+i]={done=i%2==0,values=i%2==0 and {} or {[1]=1,[2]=6}}
        if i<=500 then shared[9000+i]={done=false,values={[3]=7}} end
        if i<=20 then tracked[1000+i]={done=true,values={}} end
    end
    local root={chars={},accountAchievements=A.Encode(shared)}
    for i=1,60 do
        root.chars[i]={achievementProgress=A.Encode(individual),achievementTracks=A.Encode(tracked)}
    end
    local rows=A.Decode(root.chars[1].achievementProgress)
    assert(rows[1002].done); equal(rows[1001].values[2],6)
    equal(A.Fraction({{need=1},{need=10}},rows[1001]),.75)
    local bytes=A.Size(root)
    assert(bytes<300000,bytes)
    equal(bytes,218273)
end)

t.test("conquistas: aba, ordenação, chips, teclado e atalhos de recompensa",function()
    local s,U=t.configuration.mountScene(2560,1440)
    U.Toggle(true); U.SetTab(3)
    local v=U.Surface()
    equal(v.tab,3); equal(#v.rows,2)
    local a,b=unpack(v.rows)
    local A=s.n.Achievements
    assert(A.SortKey(a,1)<A.SortKey(b,1)); assert(A.SortKey(a,2)<A.SortKey(b,2))
    assert(A.SortKey(a,3)<A.SortKey(b,3))
    local function click(text)
        for _,button in ipairs(U.Surface().controls) do
            if button.description:find(text,1,true) then button.action(); return end
        end
        error(text)
    end
    click("Rastrear"); click("Rastreadas"); equal(#U.Surface().rows,1)
    click("Cinzas de Al'ar"); equal(U.Surface().tab,1); equal(U.Surface().rows[1].id,183)
    U.SetTab(3); click("Concluídas"); equal(#U.Surface().rows,1)
    click("Lâmina da Aurora"); equal(U.Surface().tab,2); equal(U.Surface().rows[1].item,1)
    U.SetTab(1); U.Key(v.root,"LEFT"); equal(U.Surface().tab,3)
end)
