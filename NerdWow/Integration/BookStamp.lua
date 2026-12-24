local _,addon=...
-- Carimbo do livro aprovado na 0.19.0 (.nb-saved; na Tela 2 nova o aviso é .cw-saved, no rodapé de section.cw):
-- forma irregular girada −12°,
-- em três camadas de textura (sombra, selo e claridade), com o texto girado junto. Entra de 1,5 para 1 em
-- 0,3 s, fica 1,4 s ("Salvo") ou 2,2 s (avisos) e some em 0,25 s, como save() e note() do mockup.
-- O livro e o modo de edição usam o mesmo carimbo, no mesmo lugar da tela.
local Stamp={}
addon.BookStamp=Stamp
local TILT=math.rad(12) -- rotate(-12deg) do CSS; no jogo, ângulo positivo gira no sentido anti-horário.
local function rgb(hex) return tonumber(hex:sub(1,2),16)/255,tonumber(hex:sub(3,4),16)/255,tonumber(hex:sub(5,6),16)/255 end
-- cubic-bezier(.2,.7,.2,1): variável --ease do :root do mockup do livro aprovado na 0.19.0.
function Stamp.Ease(p)
    if p<=0 then return 0 elseif p>=1 then return 1 end
    local t=p
    for _=1,6 do
        local x=3*(1-t)^2*t*.2+3*(1-t)*t^2*.2+t^3
        local d=3*(1-t)^2*.2+6*(1-t)*t*(.2-.2)+3*t^2*(1-.2)
        if d<=1e-6 then break end
        t=math.max(0,math.min(1,t-(x-p)/d))
    end
    return 3*(1-t)^2*t*.7+3*(1-t)*t^2+t^3
end
function Stamp.New(parent,level)
    local f=CreateFrame("Frame",nil,parent); f:EnableMouse(false); f:SetAlpha(0); f:Hide()
    if level then f:SetFrameLevel(level) end
    local function layer(name,sub,blend)
        local a=addon.BookArt[name]
        local t=f:CreateTexture(nil,"ARTWORK",nil,sub); t:SetTexture(a.path); t:SetTexCoord(0,a.u,0,a.v); t:SetAllPoints()
        if blend then t:SetBlendMode(blend) end
        return t
    end
    local s={frame=f}
    s.shadow=layer("stampShadow",-3); s.tint=layer("stampTint",-2,"BLEND"); s.light=layer("stampLight",-1,"ADD")
    s.label=f:CreateFontString(nil,"OVERLAY","GameFontNormal")
    s.label:SetJustifyH("CENTER"); s.label:SetJustifyV("MIDDLE"); s.label:SetWordWrap(true); s.label:SetNonSpaceWrap(false)
    -- anchor: região de referência; cx, cy: centro do carimbo a partir do canto superior esquerdo dela;
    -- k: unidade do livro; size: tamanho do papel bookStamp; seal e onSeal: cores do tema.
    function s.Place(anchor,cx,cy,k,size,seal,onSeal)
        s.anchor,s.cx,s.cy,s.k=anchor,cx,cy,k
        local box=(62+2*addon.BookArt.stampTint.pad)*k
        f:SetSize(box,box)
        s.tint:SetVertexColor(rgb(seal))
        local _,ready=addon.FontAPI.Apply(s.label,"bookStamp",size)
        s.label:SetTextColor(rgb(onSeal)); s.label:SetShadowOffset(0,0)
        -- Caixa útil de 62 menos o padding de 4 de cada lado; line-height 1,1.
        s.label:ClearAllPoints(); s.label:SetPoint("CENTER",f,"CENTER",0,0); s.label:SetWidth(54*k)
        s.label:SetSpacing(math.max(0,size*(1.1-1.362)))
        if s.label.SetRotation then s.label:SetRotation(TILT) end
        s.Scale(f.current or 1)
        return ready
    end
    function s.Scale(scale)
        f.current=scale; f:SetScale(scale)
        -- Deslocamentos de âncora valem na escala do próprio frame: dividir mantém o centro parado.
        if s.anchor then f:ClearAllPoints(); f:SetPoint("CENTER",s.anchor,"TOPLEFT",s.cx/scale,-s.cy/scale) end
    end
    -- Mostra o texto (Salvo ou aviso). hold: tempo antes de sumir.
    function s.Show(text,hold)
        s.label:SetText(text or addon.Text.configStamp); s.label:SetHeight(200*(s.k or 1))
        f.age=0; f.hold=hold or 1.4; f:Show()
        f:SetScript("OnUpdate",addon.Performance.Wrap("BookStamp.OnUpdate",function(self,delta)
            self.age=self.age+delta
            local fadeIn=math.min(1,self.age/.25)
            local out=self.age>self.hold and math.min(1,(self.age-self.hold)/.25) or 0
            self:SetAlpha(fadeIn*(1-out)); s.Scale(1.5-.5*Stamp.Ease(math.min(1,self.age/.3)))
            if out>=1 then self:SetScript("OnUpdate",nil); self:SetAlpha(0); self:Hide() end
        end,f))
    end
    function s.Hide() f:SetScript("OnUpdate",nil); f:SetAlpha(0); f:Hide() end
    return s
end
