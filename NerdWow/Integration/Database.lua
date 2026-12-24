local _, addon = ...

-- Infraestrutura compartilhada (MOD-04). O jogo é responsável pelo flush em disco.
-- Somente a composição usa Read/Bind; o contrato e a raiz pertencem ao diário.
addon.database = {
    Size = function()
        local total,sizes,ok=0,{},true
        local limits=addon.Schema.BUDGET
        for _,key in ipairs({"Journal","Diagnostics","SelfTest","Settings","Inventory"}) do
            local root=rawget(_G,"NerdWow_"..key)
            local bytes=root and addon.Schema.Bytes(root) or 0
            total=total+bytes
            sizes[#sizes+1]=key.."="..bytes
            if limits[key] and bytes>limits[key] then ok=false end
        end
        return total,ok and total<=limits.Total,table.concat(sizes,", ")
    end,
    Read = function()
        return NerdWow_Journal
    end,
    Bind = function(root)
        NerdWow_Journal = root
    end,
    ReadSettings = function()
        return NerdWow_Settings
    end,
    BindSettings = function(root)
        NerdWow_Settings = root
    end,
    ReadCinematicRecovery = function()
        if type(NerdWow_Settings)=="table" then return NerdWow_Settings.cinematicRecovery end
    end,
    BindCinematicRecovery = function(value)
        if type(NerdWow_Settings)~="table" then error("settings_unavailable") end
        NerdWow_Settings.cinematicRecovery=value
    end,
    -- Contador de cargas da interface (área própria do módulo Cinematic, como cinematicRecovery): devolve o da
    -- sessão anterior e o desta. Valor ausente ou inválido recomeça do zero.
    BeginCinematicSession = function()
        if type(NerdWow_Settings)~="table" then return end
        local previous=NerdWow_Settings.cinematicSession
        if type(previous)~="number" or previous~=previous or previous<0 or previous>=2^48 or previous%1~=0 then previous=0 end
        NerdWow_Settings.cinematicSession=previous+1
        return previous,previous+1
    end,
    ReadDiagnostics = function()
        return NerdWow_Diagnostics
    end,
    BindDiagnostics = function(root)
        NerdWow_Diagnostics = root
    end,
    -- Relatório do autoteste: raiz própria, dona Diagnostics/SelfTest.lua.
    ReadSelfTest = function()
        return NerdWow_SelfTest
    end,
    BindSelfTest = function(root)
        NerdWow_SelfTest = root
    end,
    -- 0.27.0: inventário da conta (Inventory/Account.lua é o dono do formato).
    ReadInventory = function()
        return NerdWow_Inventory
    end,
    BindInventory = function(root)
        NerdWow_Inventory = root
    end,
}
