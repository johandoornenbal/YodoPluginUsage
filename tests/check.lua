local inv = dofile("src/inventory.lua")
local fs = dofile("src/filesystem.lua")
local function lines(text)
    return (text .. "\n"):gmatch("([^\n]*)\n")
end
local first = [[<REAPER_PROJECT 0.1 "7.0" 100
  <MASTERFXLIST
    <VST "VST3: Shared EQ" "shared.vst3" 0 "" 123{AAAA}
    >
  >
  <TRACK
    <FXCHAIN
      <CONTAINER "Inside"
        <VST "VST3i: Another name" "shell.vst3" 0 "" 123{CCCC}
        >
        <VST "VST3: Missing" "shell.vst3" 0 "" 123{DDDD}
        >
        <VST "VST3: Shared EQ" "shared.vst3" 0 "" 123{AAAA}
        >
      >
    >
    <FXCHAIN_REC
      <JS "utility/input meter.jsfx" ""
      >
    >
    <ITEM
      <TAKEFX
        <CLAP "CLAP: Piano" "com.example.piano"
        >
        <VST "VST: Legacy" legacy.vst 0 "" 1773
        >
      >
      <SOURCE SECTION
        <VST "VST3: False match" "fake.vst3"
        >
      >
    >
  >
>]]
local second = [[<REAPER_PROJECT 0.1 "7.0" 120
  <TRACK
    <FXCHAIN
      <VST "VST3: Shared EQ renamed" "/path/shared.vst3" 0 "" 123{AAAA}
      >
      <AU "AU: New Synth" "com.example.synth"
      >
    >
  >
>]]
assert(#assert(inv.project(lines(first))) == 7)
assert(not inv.project(lines("<REAPER_PROJECT 0.1\n<TRACK\n>")))
assert(not inv.project(lines("this isn't a REAPER project")))
local installed = {
    {name="VST3: Shared EQ", ident="shared.vst3<123{AAAA}"},
    {name="VST3: Shell First", ident="shell.vst3{BBBB}"},
    {name="VST3i: Shell Second", ident="shell.vst3{CCCC}"},
    {name="JS: Input Meter", ident="utility/input meter.jsfx"},
    {name="CLAP: Piano", ident="com.example.piano"},
    {name="VST: Legacy", ident="legacy.vst<1773"},
    {name="AU: New Synth", ident="com.example.synth"},
}
local tree = {
    ["/projects"]={files={"older.RPP","ignored.rpp-bak","bad.rpp","alias.rpp"},dirs={"Sub","linked","Other.app"}},
    ["/projects/Sub"]={files={"recent.rpp"},dirs={}},
}
local contents = {["/projects/older.RPP"]=first,["/projects/Sub/recent.rpp"]=second,["/projects/bad.rpp"]="bad"}
local function entry(field)
    return function(path,index) return tree[path][field][index+1] end
end
local adapter = {
    file=entry("files"), directory=entry("dirs"),
    metadata=function(path)
        if tree[path] then return "directory" end
        if path:find("alias") or path:find("linked") then return "symbolic link" end
        return "regular file", path:find("recent") and 200 or 100
    end,
    open=function(path)
        assert(contents[path],"Unexpected source opened: "..path)
        return {lines=function() return lines(contents[path]) end,close=function() end}
    end
}
local progress = {projects=0,errors=0,skipped=0,unknown_dates=0}
local worker = coroutine.create(function()
    return fs.scan("/projects",adapter,inv,inv.catalog(installed),progress)
end)
local rows
repeat
    local ok, output = coroutine.resume(worker)
    assert(ok,output)
    rows=output
until coroutine.status(worker)=="dead"
assert(progress.projects==2 and progress.errors==1 and progress.skipped==2)
local by_name={}
for _, row in ipairs(rows) do by_name[row.name]=row end
assert(#rows==8)
local shared=by_name["VST3: Shared EQ"]
assert(shared.status=="Referenced" and #shared.files==2 and shared.files[1].time==200 and shared.files[2].count==2)
assert(by_name["VST3i: Shell Second"].status=="Referenced")
assert(by_name["VST3: Shell First"].status=="Unused")
assert(by_name["VST3: Missing"].status=="Unresolved")
for _, n in ipairs({"JS: Input Meter","CLAP: Piano","AU: New Synth","VST: Legacy"}) do
    assert(by_name[n].status=="Referenced", n .. " did not match")
end
local audit=inv.catalog({{name="VST3: Same",ident="first.vst3{AAAA}"},{name="VST3: Same",ident="second.vst3{BBBB}"}})
inv.add_project(audit,"/unverified.rpp",nil,{{name="VST3: Same",ident="third.vst3{CCCC}",format="VST3"}})
local uncertain=inv.finish(audit)
assert(#uncertain==3)
local out={}
assert(inv.export({write=function(_,s) out[#out+1]=s;return true end},rows))
local csv=table.concat(out)
assert(csv:find('"Unused"',1,true))
assert(csv:find('"/projects/Sub/recent.rpp"',1,true))
assert(csv:find('"older.RPP"',1,true)==nil)
local unknown=inv.catalog({})
inv.add_project(unknown,"/no-date.rpp",nil,{{name='=bad,"name"',format="JS"}})
out={}
assert(inv.export({write=function(_,s) out[#out+1]=s;return true end},inv.finish(unknown)))
assert(table.concat(out):find([["'=bad,""name""","JS","","Unresolved","","","/no-date.rpp","","1"]],1,true))

local path=arg[1]
if path then
    local kind, timestamp=fs.metadata(path,false)
    assert(kind=="regular file" and timestamp and timestamp>0,"quoted filesystem metadata failed")
end
print("Project parsing, matching, safe traversal, timestamps and CSV passed")
