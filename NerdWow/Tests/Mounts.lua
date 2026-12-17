local t=...
local equal=t.equal
local function scene(w,h)
    local s=t.configuration.accountFixtureScene(w,h)
    for _,path in ipairs({"Inventory/Mounts","Integration/Economy","Integration/EconomyWindow","Integration/Mounts","Integration/Collections"}) do
        t.loadModule(path..".lua",s.n,s.r.env)
    end
    return s,s.n.Mounts,s.n.MountAPI
end

t.configuration.mountScene=function(w,h)
    local s,_,A=scene(w,h)
    local U=s.n.CollectionsUI
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    U.UseFixture(A.Fixture())
    return s,U
end

t.test("montarias: diário, fonte, filtros, sugestões e chances conhecidas",function()
    local s,M,A=scene(1280,720)
    local f=A.Fixture()
    local a,b,c=unpack(f.rows)
    equal(a.spell,40192); equal(a.drop.boss,733); equal(b.drop.boss,1894)
    equal(c.sourceType,3); equal(c.sourceText,"Vendedor"); assert(c.owned and c.usable and not c.drop)
    for _,case in ipairs({{"@Aurora",a,true},{"@Bruma",a,false},{"fonte:chefe",a,true},{"exp:tbc",b,true},
        {"exp:tbc",c,false},{"fonte:vendedor",c,true},{"-grifo",c,false},{"cinzas -branco",a,true},{"chance<2",b,false}}) do
        local fn=M.Filter(case[1],f.chars,f.now)
        equal(not not fn(case[2]),case[3])
    end
    for k,source in pairs({[1]="saque",[2]="missão",[3]="vendedor",[4]="criação",[6]="conquista"}) do
        local j={GetMountInfoByID=function() return "Teste",13819,1,false,false,k,false,true,1,false,false end,
            GetMountInfoExtraByID=function() return nil,nil,"Fonte" end}
        local sample=M.Read(j,1234)
        equal(sample.faction,"Alliance"); equal(sample.class,"PALADIN")
        assert(M.Filter("fonte:"..source,{},0)(sample))
        assert(not M.Filter("fonte:chefe",{},0)(sample))
    end
    equal(a.drop.chance,1.7)
    assert(M.Filter("chance<2",{},0)(a)); assert(not M.Filter("chance<1",{},0)(a))
    equal(M.Suggest("@au",f.chars)[1],"@Aurora")
end)

t.test("montarias: trava da conta, expiração e somente mortes vistas durante rastreio",function()
    local s,M,A=scene(1280,720)
    local env=s.r.env
    env.GetNumSavedInstances=function() return 1 end
    env.GetSavedInstanceInfo=function() return "Raide",1,60,4,true,false,nil,true,nil,nil,4,1,nil,550 end
    env.GetSavedInstanceEncounterInfo=function(_,i) return "Chefe",733+i,i==4 end
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Luz"},100)
    local c={mounts=db.Mounts("a")}
    local a=A.Fixture().rows[1]
    equal(M.Status(a,c,100),"Sem leitura")
    M.Track(c.mounts,183)
    c.mounts.locks=A.Snapshot(100)
    equal(M.Status(a,c,110),"Derrotado"); equal(M.Status(a,c,160),"Livre")
    local track=c.mounts.tracks[183]
    equal(track.attempts,0)
    M.Kill(c.mounts,733,2,160,200); equal(track.attempts,0)
    M.Kill(c.mounts,733,4,160,200); M.Kill(c.mounts,733,4,161,200)
    equal(track.attempts,1); equal(M.Status(a,c,199),"Derrotado")
    M.Track(c.mounts,183); M.Kill(c.mounts,733,4,201,250); equal(track.attempts,1)
    equal(db.Mounts("b"),nil)
end)

t.test("montarias: janela virtualizada, busca, seleção e geometria",function()
    for _,size in ipairs({{1280,720},{2560,1440}}) do
        local s,M,A=scene(unpack(size))
        local U=s.n.CollectionsUI
        U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
        s.settings.Set("textSize",130)
        local f=A.Fixture()
        U.UseFixture(f)
        assert(U.Toggle(true))
        local v=U.Surface()
        equal(#v.rows,3); assert(v.geometry.capacity>=6)
        U.Query("fonte:chefe"); equal(#U.Surface().rows,2)
        U.Key(v.root,"DOWN"); equal(U.Surface().selected,2)
        U.Key(v.root,"ESCAPE"); assert(not v.root:IsShown())
    end
end)

t.test("montarias: busca fatiada cancela consulta anterior e limita controles",function()
    local s,M,A=scene(1280,720)
    local U,env=s.n.CollectionsUI,s.r.env
    local queue,clock={},0
    env.debugprofilestop=function() clock=clock+.2; return clock end
    env.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    local f=A.Fixture()
    for i=4,3000 do f.rows[i]=f.rows[3] end
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    U.UseFixture(f); U.Toggle(true)
    assert(#queue>0)
    U.Query("fonte:vendedor")
    while #queue>0 do table.remove(queue,1)() end
    local v=U.Surface()
    equal(#v.rows,2998)
    assert(#v.controls<=2*v.geometry.capacity+10)
    U.Key(v.root,"END"); equal(U.Surface().selected,2998)
end)

t.test("montarias: eventos do cliente, leitura inicial e reinícios distintos",function()
    local s,M,A=scene(1280,720)
    local env=s.r.env
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Luz"},100)
    local callback,asked
    env.C_MountJournal={}
    env.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) callback=fn end} end
    env.RequestRaidInfo=function() asked=true end
    env.GetNumSavedInstances=function() return 0 end
    env.GetServerTime=function() return 100 end
    env.GetQuestResetTime=function() return 10 end
    env.C_DateAndTime={GetSecondsUntilWeeklyReset=function() return 50 end}
    env.issecretvalue=function() return false end
    local diff=2
    env.GetInstanceInfo=function() return nil,nil,diff end
    s.n.AccountInventoryAPI.Me=function() return {guid="eu"} end
    A.Initialize(db)
    callback(nil,"PLAYER_ENTERING_WORLD"); assert(asked)
    callback(nil,"UPDATE_INSTANCE_INFO")
    local d=db.Mounts("eu")
    equal(#d.locks,0)
    M.Track(d,213); M.Track(d,183)
    callback(nil,"ENCOUNTER_END",1894,"",2,5,0); equal(d.tracks[213].attempts,0)
    callback(nil,"BOSS_KILL",1894)
    callback(nil,"ENCOUNTER_END",1894,"",2,5,1)
    equal(d.kills[213],110); equal(d.tracks[213].attempts,1)
    diff=4
    callback(nil,"BOSS_KILL",733)
    equal(d.kills[183],150); equal(d.tracks[183].attempts,1)
end)

t.test("montarias: diário ao vivo simulado, seleção do rastreio e chips",function()
    local s,M,A=scene(1280,720)
    local U,env=s.n.CollectionsUI,s.r.env
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Luz"},100)
    db.Mounts("eu").locks={}
    local ids={183,213}
    env.GetServerTime=function() return 100 end
    env.C_Timer={After=function(_,fn) fn() end}
    env.C_MountJournal={GetMountIDs=function() return ids end,
        GetMountInfoByID=function(id) return "Ave "..id,M.drops[id].spell,123,false,false,1,false,false,nil,false,false end,
        GetMountInfoExtraByID=function() return nil,nil,"Fonte" end}
    A.Initialize(db)
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    assert(U.Toggle(true))
    equal(#U.Surface().rows,2)
    for _,b in ipairs(U.Surface().controls) do
        if b.description:find("Luz",1,true) then b.action(); break end
    end
    assert(db.Mounts("eu").tracks[183].active)
    for _,b in ipairs(U.Surface().controls) do
        if b.description:find("Rastreadas",1,true) then b.action(); break end
    end
    equal(#U.Surface().rows,1)
end)
