-- SPDX-License-Identifier: GPL-2.0-only
local _, ns = ...
ns.RegisterModule("PALADIN", "Session", function()
    local P, number = ns.Paladin, ns.ReadAPI.Num
    local S = {}
    S.__index = S

    local function positive(n)
        return number(n) and n > 0 and n % 1 == 0
    end

    function P.new(read)
        local s = setmetatable({page = 0, target = 1, token = 0, last = 0,
            paid = {}, pending = {}, completed = {}, floor = 0}, S)
        s:refresh(read, false)
        return s
    end

    function S:changeTarget()
        self.target = self.target + 1
        self.task = nil
    end

    function S:refresh(read, switched)
        self.page = self.page + 1
        local known, _, unknown = P.book(read)
        self.known, self.unknown = known, unknown
        if switched then
            self:changeTarget()
            self.pending = {}
        end
    end

    local tasks = {take = true, clean = true, heal = true, area = true}
    function S:assign(kind, token, expires, page, target)
        if not tasks[kind] or not positive(token) or token <= self.token
            or not number(expires) or page ~= self.page or target ~= self.target then return false end
        self.token = token
        self.task = {kind = kind, expires = expires}
        return true
    end

    function S:expire(now)
        for key, request in pairs(self.pending) do
            if request.expires <= now then self.pending[key] = nil end
        end
        if self.task and self.task.expires <= now then self.task = nil end
    end

    -- castKey is a local monotonically allocated identifier, never a GUID.
    -- A pending request is separate from a confirmed resource expenditure.
    function S:request(id, castKey, expires)
        local key = P.family[id]
        if not key or not positive(castKey) or not number(expires)
            or castKey <= self.floor or self.completed[castKey] then return false end
        local old = self.pending[key]
        if old and old.castKey >= castKey then return false end
        self.pending[key] = {id = id, castKey = castKey, expires = expires}
        return true
    end

    function S:cancel(id, castKey)
        local key = P.family[id]
        local request = self.pending[key]
        if request and request.id == id and request.castKey == castKey then
            self.pending[key] = nil
            return true
        end
        return false
    end

    function S:blocked(key)
        for _, member in ipairs(P.cooldowns.family[key]) do
            if self.pending[member] then return true end
        end
        -- Alternative buttons for the same task must wait for the first result.
        if (key == "Cleanse" or key == "Purify") and (self.pending.Cleanse or self.pending.Purify) then
            return true
        end
        if (key == "Judgement" or key == "SwiftJudgement")
            and (self.pending.Judgement or self.pending.SwiftJudgement) then return true end
        if P.seals[P.ranks[key][1]] or key == "Judgement" or key == "SwiftJudgement" then
            for pending in pairs(self.pending) do
                if P.seals[P.ranks[pending][1]] then return true end
            end
        end
        return false
    end

    -- Only correlated player successes enter this stream. Duplicates retain
    -- their original revision even after the short cast-key cache is purged.
    function S:success(owner, id, castKey, revision, target)
        local key = P.family[id]
        if owner ~= "player" or not key or not positive(castKey) or not positive(revision)
            or revision <= self.last or self.completed[castKey] then return false end
        self.last = revision
        self:cancel(id, castKey)
        self.floor = math.max(self.floor, castKey - 64)
        self.completed[castKey] = true
        for seen in pairs(self.completed) do
            if seen <= self.floor then self.completed[seen] = nil end
        end
        for _, member in ipairs(P.cooldowns.family[key]) do self.paid[member] = revision end
        if self.task and (target == nil or target == self.target) then
            local kind = self.task.kind
            if (kind == "take" and (key == "Judgement" or key == "SwiftJudgement"))
                or (kind == "clean" and (key == "Cleanse" or key == "Purify")) then
                self.task = nil
            end
        end
        return true
    end
end)
