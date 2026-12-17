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
