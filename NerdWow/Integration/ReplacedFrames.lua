local _,addon=...
-- Inspeção sob demanda. Nenhuma mutação de quadros nem movimentação do cursor.
local API={}
addon.ReplacedFrames=API
local function mouseFoci()
    local query=rawget(_G,"GetMouseFoci")
    return query and query() or {}
end

local function value(frame,method,...)
    if not frame or not frame[method] then return nil end
    local ok,v=pcall(frame[method],frame,...)
    if not ok then return nil end
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end
local function name(frame)
    return value(frame,"GetDebugName") or value(frame,"GetName") or tostring(frame)
end
local function input(frame)
    return value(frame,"IsMouseEnabled")==true or value(frame,"IsMouseMotionEnabled")==true
        or value(frame,"IsMouseClickEnabled")==true or value(frame,"IsMouseWheelEnabled")==true
end
local function alpha(frame)
    local effective=value(frame,"GetEffectiveAlpha")
    if type(effective)=="number" then return effective end
    local own=value(frame,"GetAlpha")
    local parent=value(frame,"GetParent")
    return (type(own)=="number" and own or 1)*(parent and alpha(parent) or 1)
end
local function rect(frame)
    local l,b,w,h=value(frame,"GetLeft"),value(frame,"GetBottom"),value(frame,"GetWidth"),value(frame,"GetHeight")
    local scale=value(frame,"GetEffectiveScale")
    if type(l)~="number" or type(b)~="number" or type(w)~="number" or type(h)~="number"
        or type(scale)~="number" then return nil end
    if frame.GetHitRectInsets then
        local left,right,top,bottom=frame:GetHitRectInsets()
        if issecretvalue and (issecretvalue(left) or issecretvalue(right) or issecretvalue(top) or issecretvalue(bottom)) then return nil end
        if type(left)=="number" and type(right)=="number" and type(top)=="number" and type(bottom)=="number" then
            l,b,w,h=l+left,b+bottom,math.max(0,w-left-right),math.max(0,h-top-bottom)
        end
    end
    return string.format("%.0f,%.0f %.0fx%.0f",l*scale,b*scale,w*scale,h*scale)
end
function API.Describe(frame)
    return string.format("%s | pai=%s | visível=%s alfa=%s mouse=%s movimento=%s clique=%s roda=%s | área=%s",
        name(frame),name(value(frame,"GetParent")),tostring(value(frame,"IsVisible")),
        tostring(alpha(frame)),tostring(value(frame,"IsMouseEnabled")),
        tostring(value(frame,"IsMouseMotionEnabled")),tostring(value(frame,"IsMouseClickEnabled")),
        tostring(value(frame,"IsMouseWheelEnabled")),rect(frame) or "indisponível")
end

-- Varredura das árvores de substituição completas (inclusive quadros transparentes).
-- GetMouseFoci consulta somente o cursor real; a inspeção das áreas usa a geometria dos próprios quadros.
function API.Audit()
    local issues,areas,seen,unknown={}, {}, {}, {}
    local checked=0
    local function visit(frame,mode,root)
        if not frame or seen[frame] then return end
        seen[frame]=true; checked=checked+1
        if value(frame,"IsForbidden")==true then
            issues[#issues+1]="região substituída restrita"; return
        end
        local visible=value(frame,"IsVisible")==true
        if visible then
            if input(frame) then issues[#issues+1]=name(frame).." mouse/roda ["..(rect(frame) or "sem retângulo").."]" end
            if mode=="hidden" then issues[#issues+1]=name(frame).." visível"
            elseif mode=="alpha" and alpha(frame)>0 then
                issues[#issues+1]=name(frame).." desenho"
            end
            if value(frame,"GetScript","OnUpdate") then issues[#issues+1]=name(frame).." OnUpdate" end
        end
        if root then areas[#areas+1]=name(frame).." ["..(rect(frame) or "sem retângulo").."]" end
        if mode=="wrapper" then
            -- Os filhos nativos não substituídos (indicadores, Modo de edição) continuam funcionais.
            if frame.GetRegions then
                for _,region in ipairs({frame:GetRegions()}) do visit(region,"hidden") end
            end
        else
            if frame.GetChildren then for _,child in ipairs({frame:GetChildren()}) do visit(child,mode) end end
            if frame.GetRegions then for _,region in ipairs({frame:GetRegions()}) do visit(region,mode) end end
        end
    end
    local minimap=addon.MinimapFrameUI
    if minimap and minimap.ReplacedTargets then
        for frame,state in pairs(minimap.ReplacedTargets()) do visit(frame,state.wrapper and "wrapper" or "hidden",true) end
    end
    local bags=addon.BagWindow
    if bags and bags.Enabled and bags.Enabled() and addon.NativeBags then
        for _,key in ipairs(addon.NativeBags.NAMES) do
            if key~=addon.NativeBags.REPLACEMENT then visit(rawget(_G,key),"hidden",true) end
        end
    end
    if addon.ConversationPlatform and addon.ConversationPlatform.ReplacedRoots then
        for _,frame in ipairs(addon.ConversationPlatform.ReplacedRoots()) do visit(frame,"alpha",true) end
    end
    if addon.NativeActions then addon.NativeActions.Audit(visit,issues) end
    if addon.NativePet then addon.NativePet.Audit(visit,issues) end
    if addon.NativeStance then addon.NativeStance.Audit(visit,issues) end
    if addon.NativePlayer then addon.NativePlayer.Audit(visit,issues,unknown) end
    if addon.NativeTarget then addon.NativeTarget.Audit(visit,issues,unknown) end
    if addon.NativeStatusBars then
        for frame,saved in pairs(addon.NativeStatusBars.Targets()) do
            visit(frame,"hidden",true)
            if value(frame,"IsShown")==true or input(frame) then issues[#issues+1]=name(frame).." barra ativa" end
            for _,event in ipairs(saved.events) do
                if value(frame,"IsEventRegistered",event) then issues[#issues+1]=name(frame).." "..event end
            end
        end
    end
    local notices=addon.NotificationsUI and addon.NotificationsUI.Surface and addon.NotificationsUI.Surface()
    local alert=rawget(_G,"AlertFrame")
    if notices and notices.alertOff and alert then
        checked=checked+1
        areas[#areas+1]="AlertFrame/ACHIEVEMENT_EARNED"
        if value(alert,"IsEventRegistered","ACHIEVEMENT_EARNED") then issues[#issues+1]="AlertFrame evento de conquista" end
    end
    for _,frame in ipairs(mouseFoci()) do
        if seen[frame] and input(frame) and value(frame,"IsVisible")==true then
            issues[#issues+1]="foco real: "..name(frame)
        end
    end
    table.sort(unknown)
    table.sort(areas); table.sort(issues)
    return #issues==0,string.format("%d regiões examinadas%s",checked,#issues>0 and ": "..table.concat(issues,", ") or ""),areas,unknown
end

function API.Print(printLine)
    local foci=mouseFoci()
    printLine("Quadros sob o cursor ("..#foci..")")
    for _,frame in ipairs(foci) do printLine(API.Describe(frame)) end
    local passed,detail,areas,unknown=API.Audit()
    printLine((passed and "replaced_off OK: " or "replaced_off FALHOU: ")..detail)
    for _,item in ipairs(unknown) do printLine("Não verificável: "..item) end
    for _,area in ipairs(areas) do printLine(area) end
end
