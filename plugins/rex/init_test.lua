local file, root = arg[1], arg[2]
local plugin, action, key, split, folder

rex = {
  plugin = function(given) plugin = given end,
  action = function(given) action = given end,
  bind = function(given, name) key = given .. " " .. name end,
  log = function() end,
  ui = { input = function() return "asked.md" end },
  block = { call = function() return folder and { pwd = folder } end },
  call = function(method, given)
    assert(method == "session.new_split")
    split = given
    return {}
  end,
}

local function opened(path)
  action.run({ session_id = "s", block_id = "b" }, { path = path })
  assert(split.session_id == "s" and split.anchor_id == "b")
  assert(split.layout.block.flavor == "sh.pluk.markdown.page")
  return split.layout.block.options.path
end

dofile(file).setup{ key = "ctrl+b>m" }
assert(plugin.command[1] == root .. "/bin/markdown-rex", plugin.command[1])
assert(plugin.command[2] == "--rex-plugin")
assert(key == "ctrl+b>m " .. action.name)
assert(opened("/a.md") == "/a.md")
assert(opened("~/a.md") == "~/a.md")
assert(not pcall(opened, "a.md"))
folder = "file://host/a%20b"
assert(opened("c.md") == "/a b/c.md")
assert(opened(nil) == "/a b/asked.md")
folder = "/plain"
assert(opened("c.md") == "/plain/c.md")

dofile(file).setup{ command = "/other" }
assert(plugin.command[1] == "/other")

plugin, rex.plugin = nil, nil
dofile(file).setup()
assert(plugin == nil)
print("plugins/rex/init.lua: ok")
