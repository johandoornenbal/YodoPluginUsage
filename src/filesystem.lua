local M = {}
local function quote(text)
    return "'" .. text:gsub("'", "'\\''") .. "'"
end

function M.metadata(path, mac)
    -- Use a fixed executable and a quoted operand. An absolute path also
    -- prevents a project filename from being interpreted as a stat option.
    if path:sub(1,1) ~= "/" or path:find("\0", 1, true) then return nil end
    local format = mac and "-f '%HT|%m'" or "-c '%F|%Y'"
    local pipe = io.popen("LC_ALL=C /usr/bin/stat " .. format .. " " .. quote(path) .. " 2>/dev/null", "r")
    if not pipe then return nil end
    local output = pipe:read("*l") or ""
    local ok = pipe:close()
    if not ok then return nil end
    local kind, timestamp = output:match("^([^|]+)|(-?%d+)$")
    return kind and kind:lower(), tonumber(timestamp)
end

function M.scan(root, adapter, inventory, model, progress)
    -- Traverse incrementally. Skip symlink directories and packages to keep
    -- scans inside the selected project tree.
    local function join(folder, name)
        return folder:gsub("/+$","") .. "/" .. name
    end
    local folders = {{path=root, files=0, dirs=0}}
    while #folders > 0 do
        local folder = folders[#folders]
        local name = adapter.file(folder.path,folder.files)
        if name then
            folder.files = folder.files + 1
            if name:lower():match("%.rpp$") then
                local path = join(folder.path,name)
                local kind, modified = adapter.metadata(path)
                if kind and kind:find("symbolic link",1,true) then
                    progress.skipped = progress.skipped + 1
                else
                    local file = adapter.open(path,"rb")
                    if file then
                        progress.file = file
                        local ok, refs = pcall(inventory.project,file:lines(),coroutine.yield)
                        file:close()
                        progress.file = nil
                        if ok and refs then
                            inventory.add_project(model,path,modified,refs)
                            progress.projects = progress.projects + 1
                            if not modified then progress.unknown_dates = progress.unknown_dates + 1 end
                        else
                            progress.errors = progress.errors + 1
                        end
                    else
                        progress.errors = progress.errors + 1
                    end
                end
            end
        else
            local dir = adapter.directory(folder.path,folder.dirs)
            if not dir then table.remove(folders)
            else
                folder.dirs = folder.dirs + 1
                if dir ~= "." and dir ~= ".." and not dir:lower():match("%.app$") then
                    local path = join(folder.path,dir)
                    if adapter.metadata(path) == "directory" then
                        folders[#folders + 1] = {path=path, files=0, dirs=0}
                    else
                        progress.skipped = progress.skipped + 1
                    end
                end
            end
        end
        coroutine.yield()
    end
    return inventory.finish(model)
end
return M
