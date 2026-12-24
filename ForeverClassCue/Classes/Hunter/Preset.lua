-- SPDX-License-Identifier: MIT
select(2,...).RegisterModule("HUNTER","Preset",function(...)
local _,ns=...
local preset={x=118,y=44,mainSize=46,stingSize=34,trueshotSize=ns.Layout.burstSize,trackingSize=28,
    manaSize=28,airSize=28,prepSize=ns.Layout.prep.prepSize,prepX=ns.Layout.prep.prepX,prepY=ns.Layout.prep.prepY,burstSize=ns.Layout.burstSize,burstSpacing=ns.Layout.burstGap,
    swingX=2,swingY=-60,swingWidth=154,swingHeight=6,swingFont=11,hawkWidth=94,hawkHeight=15,
    hawkFont=11,previewFontSize=18,jointScale=100,cueSpacing=6,auxiliaryLayoutVersion=1,groupLayoutVersion=1}
ns.HunterPreset=preset

end)
