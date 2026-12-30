-- SPDX-License-Identifier: GPL-2.0-only
local _,ns=...

local S,P=ns.Skin,ns.Profiles
function ns.BuildProfiles(pg,addNote,refreshers)
    local controls={}
    ns.profileControls=controls
    local selected,confirm,pending,summary
    local items={}
    local function row(card,h) return card.row(h or 40) end
    local function place(key,w,x)
        w:SetPoint("LEFT",w:GetParent(),"LEFT",x,0)
        controls[key]=w
        items[#items+1]=w
        return w
    end
    local function button(parent,key,title,x,width,action)
        return place(key,S.Button(parent,title,width,function()
            if P.Blocked() then return end
            action()
        end),x)
    end
    local function reset()
        pending=nil;confirm=nil
        if controls.replace then controls.replace:SetText("覆盖当前方案") end
    end
    local function report(ok,text)
        reset()
        if ok then
            selected=nil
            controls.name.eb:SetText("")
            ns.RefreshOptions()
        end
        summary:SetText(text)
        S.Paint(summary,ok and S.C.accent or S.C.warn)
    end
    local current=pg.section("角色与方案")
    local title=addNote(current,"",nil,"GameFontHighlightSmall",2)
    addNote(current,"共用同一方案的角色会共用布局，职业设置按职业保存。单独调整前，请先复制一份。")
    local source=row(current)
    local picker=place("source",S.Dropdown(source,{w=250,maxRows=6,values=P.List,
        get=function() return selected or P.current or "默认" end,
        show=function(v) return v end,
        set=function(v) selected=v;reset();summary:SetText("已选择来源  "..v) end}),12)
    local function target() return selected or P.current end
    button(source,"switch","切换方案",274,112,function() report(P.Change("switch",target())) end)
    button(source,"replace","覆盖当前方案",396,174,function()
        local k=target()
        if not k or k==P.current then report(false,"请先选择其他来源方案。");return end
        if confirm==k then report(P.Change("replace",k));return end
        reset();confirm=k
        controls.replace:SetText("确认覆盖当前方案")
        summary:SetText("将用「"..k.."」覆盖「"..P.current.."」的当前职业设置与共享布局。")
    end)
    local dest=row(current)
    local name=place("name",S.Input(dest,250,26,"新方案名称",function() confirm=nil;controls.replace:SetText("覆盖当前方案") end),12).eb
    button(dest,"new","新建默认方案",274,132,function() report(P.Change("new",nil,name:GetText())) end)
    button(dest,"copy","复制所选方案并切换",416,154,function() report(P.Change("copy",target(),name:GetText())) end)
    local transfer=pg.section("分享配置")
    addNote(transfer,ns.prepOnly and "只分享当前天赋的资源监控设置。导入时保留原准备设置。" or "导出当前职业设置和生效布局。选中后按 Ctrl+C 复制。导入请粘贴字符串，填写新方案名称，再校验并另存。")
    local code=place("code",S.Input(row(transfer),558,28,"粘贴配置字符串",reset),12).eb
    code:SetMaxLetters(8193)
    local actions=row(transfer)
    button(actions,"export","导出当前方案",12,168,function()
        local result=P.Export()
        if not result then report(false,"当前设置无法导出。");return end
        code:SetText(result);code:SetFocus();code:HighlightText()
        report(false,"已选中字符串，请按 Ctrl+C 复制。")
        S.Paint(summary,S.C.accent)
    end)
    button(actions,"inspect","校验字符串",190,158,function()
        reset()
        local ok,msg=P.Inspect(code:GetText())
        if ok then pending=code:GetText() end
        summary:SetText(msg);S.Paint(summary,ok and S.C.accent or S.C.warn)
    end)
    button(actions,"import","导入为新方案并切换",358,212,function()
        if not pending or code:GetText()~=pending then report(false,"请先校验当前字符串。");return end
        report(P.Import(name:GetText(),pending))
    end)
    summary=addNote(transfer,"",nil,"GameFontHighlightSmall",2)
    controls.summary=summary
    pg.frame:HookScript("OnHide",function()
        reset();code:ClearFocus();name:ClearFocus();summary:SetText("")
    end)
    refreshers[#refreshers+1]=function()
        local blocked=P.Blocked()
        if blocked then reset();summary:SetText("") end
        title:SetText("当前方案  "..(P.current or "默认")..(blocked and "    请脱战并结束预览后操作。" or ""))
        picker.Update()
        for _,w in ipairs(items) do S.SetEnabled(w,not blocked) end
    end
end
