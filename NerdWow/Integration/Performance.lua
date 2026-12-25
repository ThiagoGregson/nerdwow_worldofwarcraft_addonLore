local addonName,addon=...
local P={}
addon.Performance=P
-- O cliente mede por addon. Só envolvemos callbacks próprios, no registro.
-- Nenhuma substituição de globais, métodos de frames ou funções da Blizzard.
local updates=setmetatable({},{__mode="k"})
local timers=setmetatable({},{__mode="k"})
local session,monitor
local function record(s,label,start,...)
    if session~=s then return ... end
    local elapsed=math.max(0,debugprofilestop()-start)
    local row=s.rows[label]
    if not row then row={count=0,sum=0,max=0}; s.rows[label]=row end
    row.count=row.count+1
    row.sum=row.sum+elapsed
    row.max=math.max(row.max,elapsed)
    return ...
end
function P.Wrap(label,fn,frame)
    if not fn then return nil end
    local event=label:find(".OnEvent",1,true)
    local function wrapped(...)
        local s=session
        if not s then return fn(...) end
        local name=label
        if event then
            local key=select(2,...)
            if type(key)=="string" then name=label.."."..key end
        end
        return record(s,name,debugprofilestop(),fn(...))
    end
    if frame then updates[frame]={name=label,fn=wrapped} end
    return wrapped
end
function P.Timer(label,register,delay,callback)
    local repeating=label:find(".NewTicker",1,true)
    local function invoke(...)
        if not repeating then timers[invoke]=nil end
        local s=session
        if not s then return callback(...) end
        return record(s,label,debugprofilestop(),callback(...))
    end
    local info={name=label,delay=delay}
    timers[invoke]=info
    info.handle=register(delay,invoke)
    return info.handle
end
local function inventory()
    local active={}
    for frame,item in pairs(updates) do
        if frame:IsVisible() and frame:GetScript("OnUpdate")==item.fn then active[item.name]=true end
    end
    for _,item in pairs(timers) do
        local h=item.handle
        if not (h and h.IsCancelled and h:IsCancelled()) then
            active[item.name.." ("..tostring(item.delay).." s)"]=true
        end
    end
    local names={}
    for name in pairs(active) do names[#names+1]=name end
    table.sort(names)
    return names
end
function P.Begin()
    if session or not rawget(_G,"debugprofilestop") then return end
    local s={rows={},active=inventory()}
    session=s
    return s
end
local function us(ms) return math.floor(ms*1000+.5) end
function P.Pause(s)
    if session==s then session=nil end
end
function P.Stop(s)
    if not s then return end
    if s==session then session=nil end
    local rows={}
    for name,r in pairs(s.rows) do
        rows[#rows+1]={name,r.count,us(r.sum/r.count),us(r.max),us(r.sum)}
    end
    table.sort(rows,function(a,b) return a[5]>b[5] or a[5]==b[5] and a[1]<b[1] end)
    return rows,s.active
end
function P.Busy() return monitor~=nil end
local function top(rows,printLine)
    local count=0
    for _,r in ipairs(rows) do
        if not r[1]:find("^Performance%.") and not r[1]:find("^SelfTest%.") then
            count=count+1
            printLine(string.format("%d. %s · %.3f ms acumulados · %d chamadas · média/máx. %d/%d µs",
                count,r[1],r[5]/1000,r[2],r[3],r[4]))
            if count==5 then break end
        end
    end
    if count<5 then printLine("Consumidores observados fora da medição: "..count) end
end
function P.Command(printLine)
    if monitor or session or addon.SelfTestAPI.Running() or InCombatLockdown() then
        printLine("Aguarde o fim do combate, autoteste ou medição em curso."); return
    end
    local api,enum=rawget(_G,"C_AddOnProfiler"),rawget(_G,"Enum")
    local metric=enum and enum.AddOnProfilerMetric and enum.AddOnProfilerMetric.LastTime
    if not (api and api.GetAddOnMetric and metric and rawget(_G,"debugprofilestop"))
        or api.IsEnabled and not api.IsEnabled() then
        printLine("Perfil de CPU indisponível neste cliente."); return
    end
    local clock=rawget(_G,"GetTimePreciseSec") or GetTime
    local samples,sum,maximum={},0,0
    printLine("ANÁLISE DE IMPACTO DA ENTREGA | desempenho local, sem controle do computador. Medindo o NerdWow por 10 s. Fique parado e fora de combate.")
    local f=P.frame or CreateFrame("Frame")
    P.frame=f
    f:Show()
    monitor=f
    local s=P.Begin()
    local start=clock()
    local function finish(why)
        f:SetScript("OnUpdate",nil)
        f:Hide()
        monitor=nil
        local rows,active=P.Stop(s)
        if why or #samples==0 then printLine(why or "Sem amostras de CPU."); return end
        local mean,peak=sum/#samples,addon.SelfTest.Percentile(samples,.95)
        local b=addon.SelfTest.PERFORMANCE
        local ok=mean<=b.average and peak<=b.peak
        printLine(string.format("Repouso · 10 s, %d quadros · CPU média/p95 (ms) · esperado <= %.1f/%.1f · observado %.3f/%.3f · máximo %.3f · %s",
            #samples,b.average,b.peak,mean,peak,maximum,ok and "APROVADO dentro do orçamento" or "REPROVADO acima do orçamento"))
        top(rows,printLine)
        for _,r in ipairs(rows) do
            if r[1]=="Performance.OnUpdate" then
                printLine(string.format("Instrumentação · %d chamadas concluídas · CPU total (µs) · esperado sem referência · observado %d · informativo",r[2],r[5]))
            end
        end
        for _,name in ipairs(active) do printLine("Ativo no início · "..name) end
    end
    local warmed=false
    f:SetScript("OnUpdate",P.Wrap("Performance.OnUpdate",function()
        if InCombatLockdown() then finish("Medição interrompida por combate."); return end
        if not warmed then warmed=true; start=clock(); return end
        local ok,value=pcall(api.GetAddOnMetric,addonName,metric)
        if not ok or type(value)~="number" or value<0 or value~=value then
            finish("Leitura de CPU indisponível."); return
        end
        samples[#samples+1]=value
        sum=sum+value
        maximum=math.max(maximum,value)
        if clock()-start>=10 then finish() end
    end,f))
end
