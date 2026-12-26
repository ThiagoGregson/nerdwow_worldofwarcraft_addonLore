local _,addon=...
local P={}
addon.CastDurationProbe=P

local events={
    UNIT_SPELLCAST_START={key="cast",getter="UnitCastingDuration",direction="ElapsedTime"},
    UNIT_SPELLCAST_CHANNEL_START={key="channel",getter="UnitChannelDuration",direction="RemainingTime"},
}
local bar,enabled,counts,zeroDuration
local reasons={"api","read","absent","timer"}
local function bucket() return {accepted=0,api=0,read=0,absent=0,timer=0,secretAccepted=0,secretDeclined=0,reset=0} end

local function observe(self,event)
    if not enabled then return end
    local spec=events[event]
    if not spec then return end
    local phase=InCombatLockdown() and "combat" or "outside"
    local row=counts[spec.key][phase]
    local getter=_G[spec.getter]
    local direction=Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection[spec.direction]
    local interpolation=Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate
    if not getter or not self.SetTimerDuration or not zeroDuration or direction==nil or interpolation==nil then
        row.api=row.api+1
        return
    end
    -- Ignora o payload do evento. A duração segue direto para o widget, sem leitura do objeto.
    local read,duration=pcall(getter,"target")
    if not read then row.read=row.read+1; return end
    local secret=issecretvalue and issecretvalue(duration)
    if not secret and duration==nil then row.absent=row.absent+1; return end
    if pcall(self.SetTimerDuration,self,duration,interpolation,direction) then
        row.accepted=row.accepted+1
        if secret then row.secretAccepted=row.secretAccepted+1 end
        -- Substitui imediatamente a duração testada por um objeto público expirado.
        if not pcall(self.SetTimerDuration,self,zeroDuration,interpolation,direction) then row.reset=row.reset+1 end
    else
        -- Erros originais podem carregar dados da unidade. Só o estágio da recusa entra no resumo.
        row.timer=row.timer+1
        if secret then row.secretDeclined=row.secretDeclined+1 end
    end
end

function P.SetEnabled(want)
    if not want then
        enabled=false
        if bar then bar:UnregisterAllEvents(); bar:SetScript("OnEvent",nil) end
        return true
    end
    if enabled then return true end
    if not bar then
        bar=CreateFrame("StatusBar")
        bar:Hide()
    end
    if not zeroDuration and C_DurationUtil and C_DurationUtil.CreateDuration then
        zeroDuration=C_DurationUtil.CreateDuration()
    end
    local ok=pcall(function()
        for event in pairs(events) do bar:RegisterUnitEvent(event,"target") end
    end)
    if not ok then P.SetEnabled(false); return false end
    counts={
        cast={outside=bucket(),combat=bucket()},
        channel={outside=bucket(),combat=bucket()},
    }
    enabled=true
    bar:SetScript("OnEvent",observe)
    return true
end

function P.Report(print,text)
    if not counts then return end
    print(enabled and text.castProbeOn or text.castProbeOff)
    for _,kind in ipairs({"cast","channel"}) do
        for _,phase in ipairs({"outside","combat"}) do
            local row=counts[kind][phase]
            local declined,total={},0
            for _,reason in ipairs(reasons) do
                local count=row[reason]
                total=total+count
                if count>0 then declined[#declined+1]=text.castProbeReasons[reason].." "..count end
            end
            print(string.format(text.castProbeRow,text.castProbeKinds[kind],text.castProbePhases[phase],
                row.accepted,total,#declined>0 and table.concat(declined,", ") or text.castProbeNoReason,
                row.secretAccepted,row.secretDeclined))
            if row.reset>0 then print(string.format(text.castProbeReset,row.reset)) end
        end
    end
end
