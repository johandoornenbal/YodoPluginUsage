local M = {}

local function filename(s)
    return (s:gsub("\\", "/"):match("([^/]+)$") or s)
end

local function normalized(s)
    return (s or ""):gsub("\\", "/"):gsub("^%./", ""):lower()
end

local function format_of(name, fallback)
    local prefix = name:match("^([%w]+)%s*:")
    if prefix then
        local format = prefix:upper():gsub("^VST3I$", "VST3"):gsub("^VSTI$", "VST")
            :gsub("^AUI$", "AU"):gsub("^CLAPI$", "CLAP"):gsub("^DXI$", "DX")
        return format
    end
    return fallback
end

local function tokens(line)
    local out, at = {}, 1
    while at <= #line do
        at = line:find("%S", at)
        if not at then break end
        local quote = line:sub(at, at)
        if quote == '"' or quote == "'" or quote == "`" then
            local finish = line:find(quote, at + 1, true)
            if not finish then break end
            out[#out + 1], at = line:sub(at + 1, finish - 1), finish + 1
        else
            local finish = line:find("%s", at) or #line + 1
            out[#out + 1], at = line:sub(at, finish - 1), finish
        end
    end
    return out
end

local chain_tags = {FXCHAIN=true, FXCHAIN_REC=true, TAKEFX=true, MASTERFXLIST=true,
    MONITORFX=true}
local plugin_tags = {VST=true, JS=true, AU=true, CLAP=true, DX=true, LV2=true, VIDEO_EFFECT=true,
    REWIRE=true}

-- Parse plugin declarations only under FX blocks. Plug-in state and media
-- source sections can contain text that looks like a declaration.
function M.project(lines, checkpoint)
    local stack, effects = {}, {}
    local first, line_number = true, 0
    for line in lines do
        line_number = line_number + 1
        if checkpoint and line_number % 512 == 0 then checkpoint() end
        if line_number == 1 then line = line:gsub("^\239\187\191", "") end
        line = line:match("^%s*(.-)%s*$")
        if first and line ~= "" then
            first = false
            if not line:match("^<REAPER_PROJECT%s") then return nil, "Invalid REAPER project header" end
        end
        if line == ">" then
            if #stack == 0 then return nil, "Unbalanced REAPER project" end
            stack[#stack] = nil
        else
            local tag, data = line:match("^<([%w_]+)%s*(.*)$")
            if tag then
                local parent = stack[#stack]
                if plugin_tags[tag] and parent and parent.fx then
                    local fields = tokens(data)
                    local name = fields[1] or tag
                    local ident = fields[2]
                    if tag == "JS" then
                        ident, name = name, "JS: " .. name
                    elseif tag == "VIDEO_EFFECT" then
                        ident, name = nil, "Video processor"
                    elseif tag == "VST" then
                        for i = 3, #fields do
                            local uid = fields[i]:match("^%-?%d+(%b{})$")
                            if uid then ident = (ident or "") .. uid; break end
                        end
                        if format_of(name,tag) == "VST" and fields[5] and fields[5]:match("^%-?%d+$")
                            and fields[5] ~= "0" and not (ident and ident:find("{",1,true)) then
                            ident = (ident or "") .. "<" .. fields[5]
                        end
                    end
                    effects[#effects + 1] = {
                        name = name, ident = ident, format = format_of(name, tag)
                    }
                end
                stack[#stack + 1] = {fx = chain_tags[tag] or (tag == "CONTAINER" and parent and parent.fx)}
            end
        end
    end
    if first or #stack ~= 0 then return nil, "Incomplete REAPER project" end
    return effects
end

local function key(format, value)
    return (format or "") .. "\0" .. normalized(value)
end

-- Keep all candidates for ambiguous names/modules (e.g. shell plug-ins).
local function add(index, k, row)
    local list = index[k] or {}
    index[k] = list
    for _, existing in ipairs(list) do if existing == row then return end end
    list[#list + 1] = row
end

local function put(index, format, value, row)
    if value and value ~= "" then add(index, key(format, value), row) end
end

local function id_parts(value)
    local ident = normalized(value)
    local uid = ident:match("{([^{}]+)}$") or ident:match("<([^<>]+)>?$")
    local module = ident:gsub("%b{}$", ""):gsub("<.*$", "")
    return ident, module, uid
end

function M.catalog(installed)
    local model = {rows={}, exact={}, module={}, uid={}, name={}, missing={}}
    local seen = {}
    for _, effect in ipairs(installed) do
        local format = format_of(effect.name, effect.format or (effect.name == "Video processor" and "VIDEO_EFFECT" or nil))
        local unique = key(format, effect.name) .. "\0" .. normalized(effect.ident)
        if not seen[unique] then
            seen[unique] = true
            local row = {name=effect.name, ident=effect.ident, format=format, status="Unused", projects={}}
            model.rows[#model.rows + 1] = row
            local exact, module, uid = id_parts(effect.ident)
            put(model.exact, format, exact, row)
            put(model.module, format, module, row)
            if format ~= "JS" then put(model.module, format, filename(module), row) end
            put(model.uid, format, uid, row)
            put(model.name, format, effect.name, row)
        end
    end
    return model
end

local function single(index, format, value)
    local entries = value and index[key(format, value)]
    if entries and #entries == 1 then return entries[1] end
end

local function match(model, ref)
    local format, exact, module, uid = ref.format, id_parts(ref.ident)
    local row = single(model.exact, format, exact) or single(model.uid, format, uid)
    if row then return row end
    local named = single(model.name, format, ref.name)
    local candidate = single(model.module, format, module)
    if not candidate and format ~= "JS" then candidate = single(model.module, format, filename(module)) end
    row = named or candidate
    local _, _, installed_uid = id_parts(row and row.ident)
    if row and (not uid or not installed_uid or uid == installed_uid) then return row end
end

function M.add_project(model, path, modified, references)
    for _, ref in ipairs(references) do
        local row = match(model, ref)
        if not row then
            local id = key(ref.format, ref.ident or ref.name)
            row = model.missing[id]
            if not row then
                row = {name=ref.name, ident=ref.ident, format=ref.format, status="Unresolved", projects={}}
                model.missing[id] = row
                model.rows[#model.rows + 1] = row
            end
        else
            row.status = "Referenced"
        end
        if not row.projects[path] then row.projects[path] = {time=modified, count=0} end
        row.projects[path].count = row.projects[path].count + 1
    end
end

function M.finish(model)
    for _, row in ipairs(model.rows) do
        row.files = {}
        for path, data in pairs(row.projects) do
            row.files[#row.files + 1] = {path=path, time=data.time, count=data.count}
        end
        table.sort(row.files, function(a, b)
            if a.time ~= b.time then return (a.time or -math.huge) > (b.time or -math.huge) end
            return a.path < b.path
        end)
    end
    table.sort(model.rows, function(a, b)
        if a.name ~= b.name then return a.name:lower() < b.name:lower() end
        return (a.ident or "") < (b.ident or "")
    end)
    return model.rows
end

function M.date(timestamp)
    return timestamp and os.date("%Y-%m-%d %H:%M", timestamp) or ""
end

local function csv(value)
    local text = tostring(value or "")
    if text:match("^%s*[=+@%-]") or text:match("^[\r\n\t]") then text = "'" .. text end
    return '"' .. text:gsub('"', '""') .. '"'
end

function M.export(file, rows)
    local function write(...)
        local fields = {...}
        for i = 1, #fields do fields[i] = csv(fields[i]) end
        return file:write(table.concat(fields, ",") .. "\r\n")
    end
    local ok, err = write("Plugin", "Format", "Identifier", "Status", "Most recent known save",
        "Latest project", "Project", "Project saved", "Instances")
    if not ok then return nil, err end
    for _, row in ipairs(rows) do
        local newest = row.files[1]
        local function item(project)
            return write(row.name, row.format or "", row.ident or "", row.status,
                newest and M.date(newest.time) or "", newest and newest.time and newest.path or "",
                project and project.path or "", project and M.date(project.time) or "",
                project and project.count or "")
        end
        if not newest then
            ok, err = item()
        else
            for _, project in ipairs(row.files) do
                ok, err = item(project)
                if not ok then return nil, err end
            end
        end
        if not ok then return nil, err end
    end
    return true
end

return M
