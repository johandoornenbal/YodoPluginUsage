-- @description YODO Plugin Usage
-- @version 1.0.0
local r = reaper
local directory = debug.getinfo(1,"S").source:sub(2):match("^(.*[/\\])")
local inventory, files = dofile(directory.."inventory.lua"), dofile(directory.."filesystem.lua")
local ns = "YodoPluginUsage"
local mac = r.GetOS():find("OSX") or r.GetOS():find("macOS")
if not mac and not r.GetOS():find("Linux") then
    r.ShowMessageBox("This version supports macOS and Linux.","YODO Plugin Usage",0)
    return
end

local root = r.GetExtState(ns,"folder")
local rows, filtered, selected, worker, progress = {}, {}, nil, nil, nil
local filter, query, offset, detail_offset = "All", "", 0, 0
local status = "Choose your REAPER project folder, then scan."
local adapter = {
    file=r.EnumerateFiles, directory=r.EnumerateSubdirectories,
    metadata=function(path) return files.metadata(path,mac) end, open=io.open
}

local function refresh()
    filtered, selected, offset, detail_offset = {}, nil, 0, 0
    local search = query:lower()
    for _, row in ipairs(rows) do
        local haystack = (row.name.." "..(row.ident or "").." "..(row.format or "")):lower()
        if (filter == "All" or row.status == filter) and haystack:find(search,1,true) then
            filtered[#filtered+1] = row
        end
    end
end

local function choose()
    local ok, path = r.GetUserInputs("REAPER projects",1,"Absolute project folder,extrawidth=360",root)
    if not ok then return end
    path = path:gsub("/+$","")
    if path == "" then path = "/" end
    if adapter.metadata(path) ~= "directory" then status = "Enter an existing folder path."; return end
    root, rows = path, {}
    refresh()
    r.SetExtState(ns,"folder",root,true)
    status = "Folder set. Click Scan."
end

local function scan()
    if adapter.metadata(root) ~= "directory" then status = "Choose an existing project folder first."; return end
    local installed = {}
    local i = 0
    while true do
        local ok, name, ident = r.EnumInstalledFX(i)
        if not ok then break end
        installed[#installed+1] = {name=name, ident=ident}
        i = i+1
    end
    progress = {projects=0, errors=0, skipped=0, unknown_dates=0}
    worker = coroutine.create(function()
        return files.scan(root,adapter,inventory,inventory.catalog(installed),progress)
    end)
    status = "Scanning saved .rpp projects…"
end

local function cancel_scan()
    worker = nil
    if progress and progress.file then
        progress.file:close()
        progress.file = nil
    end
end

local function scan_step()
    local deadline = r.time_precise()+.010
    repeat
        local ok, result = coroutine.resume(worker)
        if not ok then
            cancel_scan()
            status = "Scan failed: " .. tostring(result)
            return
        end
        if coroutine.status(worker) == "dead" then
            worker, rows = nil, result
            refresh()
            status = string.format("%d projects · %d unreadable · %d skipped · %d without dates",
                progress.projects,progress.errors,progress.skipped,progress.unknown_dates)
            return
        end
    until r.time_precise() >= deadline
end

local function export()
    local ok, path = r.GetUserInputs("Export results",1,"Absolute CSV output path,extrawidth=360",
        root:gsub("/+$","").."/YODO Plugin Usage.csv")
    if not ok then return end
    if path:sub(1,1) ~= "/" or not path:lower():match("%.csv$") then
        status = "Enter an absolute path ending in .csv."; return
    end
    local existing = io.open(path,"rb")
    if existing then
        existing:close()
        if r.ShowMessageBox("Replace the existing report?","Export CSV",4) ~= 6 then return end
    end
    local temporary = path .. ".yodo-" .. os.time() .. "-" .. math.random(1000000)
    local handle, err = io.open(temporary,"wb")
    if not handle then status = tostring(err); return end
    local wrote, error_message = inventory.export(handle,filtered)
    local closed, close_error = handle:close()
    local moved, move_error
    if wrote and closed then moved, move_error = os.rename(temporary,path) end
    if not moved then os.remove(temporary) end
    status = moved and "CSV exported." or tostring(error_message or close_error or move_error)
end

local cream, ink, gold, ash, muted = {0.96,0.93,0.86}, {0.13,0.17,0.15},
    {0.86,0.68,0.38}, {0.22,0.26,0.24}, {0.68,0.70,0.64}
local function color(c) gfx.set(c[1],c[2],c[3],1) end
local function rect(c,x,y,w,h,filled)
    color(c); gfx.rect(x,y,w,h,filled and 1 or 0)
end
local function text(s,x,y,pt,c,right)
    color(c); gfx.setfont(1,"Arial",pt)
    gfx.x,gfx.y=x,y
    gfx.drawstr(s,0,right or gfx.w-18,y+pt+6)
end
local clicked, old_down, action
local function hit(x,y,w,h)
    return gfx.mouse_x>=x and gfx.mouse_x<x+w and gfx.mouse_y>=y and gfx.mouse_y<y+h
end
local function button(title,x,y,w,active,enabled,callback)
    rect(active and gold or ash,x,y,w,29,true)
    rect(enabled and hit(x,y,w,29) and gold or muted,x,y,w,29,false)
    text(title,x+10,y+6,14,active and ink or (enabled and cream or muted),x+w)
    if clicked and enabled and hit(x,y,w,29) then action = callback end
end

local function draw()
    local w,h = gfx.w,gfx.h
    rect(ink,0,0,w,h,true)
    rect(cream,0,0,w,86,true)
    text("YODO AUDIO  /  REAPER",22,12,12,ink)
    text("Plugin Usage",20,34,32,ink)
    button("Folder…",w-326,31,100,false,not worker,choose)
    button(worker and "Cancel" or "Scan",w-215,31,84,false,worker or root~="",function()
        if worker then cancel_scan();status="Scan cancelled." else scan() end
    end)
    button("Export CSV",w-120,31,100,false,#filtered>0 and not worker,export)
    text(root~="" and root or "No project folder selected",22,101,14,gold)
    local x=22
    for i, name in ipairs({"All","Referenced","Unused","Unresolved"}) do
        local width=({54,106,82,109})[i]
        button(name,x,129,width,filter==name,true,function() filter=name;refresh() end)
        x=x+width+9
    end
    button("Search…",x+5,129,95,query~="",true,function()
        local ok, value = r.GetUserInputs("Find plugins",1,"Name, format or identifier,extrawidth=220",query)
        if ok then query=value;refresh() end
    end)
    if query~="" then text(query,x+113,135,14,cream) end
    local bottom = math.max(262,h-168)
    local visible = math.max(1,math.floor((bottom-210)/25))
    local wheel = math.floor(gfx.mouse_wheel/120)
    gfx.mouse_wheel=0
    if wheel~=0 then
        if selected and gfx.mouse_y>bottom+32 then
            detail_offset=math.max(0,math.min(#selected.files-4,detail_offset-wheel*3))
        else
            offset=math.max(0,math.min(#filtered-visible,offset-wheel*3))
        end
    end
    local status_x, date_x = math.floor(w*.53), math.floor(w*.67)
    text("Plugin",24,180,13,gold,status_x-8)
    text("Status",status_x,180,13,gold,date_x-8)
    text("Last seen in a saved project",date_x,180,13,gold,w-126)
    text("Projects",w-114,180,13,gold)
    for i=1,visible do
        local row=filtered[offset+i]
        if not row then break end
        local y=201+(i-1)*25
        if row==selected or (offset+i)%2==0 then rect(ash,18,y,w-36,24,true) end
        text(row.name,24,y+4,13,cream,status_x-8)
        text(row.status,status_x,y+4,13,row.status=="Unresolved" and gold or muted,date_x-8)
        local latest=row.files[1]
        text(latest and (inventory.date(latest.time)~="" and inventory.date(latest.time) or "Unknown date") or "—",
            date_x,y+4,13,cream,w-126)
        text(tostring(#row.files),w-112,y+4,13,cream)
        if clicked and hit(18,y,w-36,24) then selected,detail_offset=row,0 end
    end
    rect(ash,18,bottom+5,w-36,126,true)
    if selected then
        text(selected.name .. "  /  " .. #selected.files .. " projects",25,bottom+12,14,gold)
        for i=1,4 do
            local item=selected.files[detail_offset+i]
            if not item then break end
            local date=inventory.date(item.time)
            text((date~="" and date or "Unknown date").."  ·  "..item.count.."  ·  "..item.path,
                25,bottom+33+(i-1)*21,13,cream)
        end
    else
        text("Select a plugin to see the saved projects that reference it.",25,bottom+12,14,muted)
    end
    text(worker and string.format("Scanning… %d projects",progress.projects) or status,22,h-25,13,muted)
end

local function frame()
    if gfx.getchar()<0 then return end
    if worker then scan_step() end
    local down=(gfx.mouse_cap&1)~=0
    clicked,old_down,action=down and not old_down,down,nil
    draw()
    gfx.update()
    if action then action() end
    r.defer(frame)
end
gfx.init("YODO Plugin Usage",980,650)
r.atexit(function() cancel_scan(); gfx.quit() end)
frame()
