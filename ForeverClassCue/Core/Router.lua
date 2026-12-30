-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...

-- One TOC. Only the active class constructs frames or subscribes to events.
local addon=...
local registry={}
function ns.RegisterModule(token,name,init)
    local modules=registry[token] or {}
    registry[token]=modules
    assert(not modules[name],name)
    modules[name]=true
    modules[#modules+1]=init
end

function ns.Prepare()
    if ns.prepared then return ns.active end
    local _,token=ns.ReadAPI.Pair(UnitClass,"player")
    local ok,_,_,_,build=pcall(GetBuildInfo)
    build=ns.Clean(build)
    ns.prepared=true
    local supported=ok and type(build)=="number" and build>=16000 and build<20000
    local chosen=supported and registry[token]
    registry={}
    if not chosen then
        if supported and ns.Consumables and ns.Consumables.source.classes[token] then
            ns.active=token;ns.prepOnly=true
            return token
        end
        return
    end
    for _,init in ipairs(chosen) do init(addon,ns) end
    ns.active=token
    return token
end

BINDING_HEADER_FCCASSIST="Forever Class Cue"
BINDING_NAME_FCCTOGGLESINGLE="切换临时单体锁定"
function ForeverClassCue_ToggleSingle()
    if ns.started and ns.ToggleSingle then ns.ToggleSingle() end
end
local boot=CreateFrame("Frame")
ns.events=boot
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent",function(self,event)
    if event~="PLAYER_LOGIN" or ns.launched then return end
    ns.launched=true
    local ok,started=pcall(function()
        if not ns.Prepare() then return false end
        if ns.prepOnly then return ns.Preparation.standalone() end
        if ns.Record then pcall(ns.Record.start) end
        if ns.ClassAdapter then return ns.StartLive(ns.ClassAdapter) end
        return ns.StartClass and ns.StartClass()
    end)
    if not ok then
        ns.lastError=true
        print("Forever Class Cue 加载失败，请重载界面。")
        return
    end
    ns.started=started==true
    if ns.started and ns.TeamDebuffs then pcall(ns.TeamDebuffs.start) end
    if ns.started and ns.ManaDisplay.supports(ns.active) then
        if not pcall(ns.ManaDisplay.start,ns.active) then ns.ManaDisplay.failed=true end
    end
end)
SLASH_FOREVERCLASSCUE1="/fcc"
SlashCmdList.FOREVERCLASSCUE=function(message)
    if ns.started and not ns.prepOnly and ns.Record and ns.Record.command(message) then return end
    if ns.started and ns.Command then ns.Command(message)
    else print("Forever Class Cue 当前职业或客户端未启用，请确认版本和加载状态。") end
end
