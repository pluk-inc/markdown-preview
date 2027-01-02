local M = {}

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = source:match("^(.*)/lua/[^/]+/init%.lua$") or source:match("^(.*)/init%.lua$")

local function full(path)
  if path:match("^[/~]") then return path end
  local told = rex.block.call("com.superlogical.terminal", "pwd", {})
  local folder = told and told.pwd or ""
  if folder:match("^file://") then
    folder = folder:gsub("^file://[^/]*", ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
  end
  if folder == "" then error("Write the full path of the file", 0) end
  return folder .. "/" .. path
end

local function open(ctx, args)
  local path = args and args.path
  if not path then
    path = rex.ui.input{ title = "Open Markdown File", placeholder = "README.md" }
  end
  if not path or path == "" then return end
  local _, err = rex.call("session.new_split", {
    session_id = ctx.session_id,
    anchor_id = ctx.block_id,
    direction = "horizontal",
    side = "after",
    focus = true,
    layout = { block = { flavor = "sh.pluk.markdown.page", options = { path = full(path) } } },
  })
  if err then error(err, 0) end
end

function M.setup(opts)
  opts = opts or {}
  if not rex.plugin then
    rex.log("warn", "Markdown Preview needs Rex Server 1.1 or later")
    return
  end
  rex.plugin{
    name = "markdown",
    command = { opts.command or root .. "/bin/markdown-rex", "--rex-plugin" },
  }
  rex.action{
    name = "markdown_open",
    title = "Open Markdown File",
    category = "Markdown",
    keywords = "preview md readme",
    args = { path = "string?" },
    run = open,
  }
  if opts.key then rex.bind(opts.key, "markdown_open") end
end

return M
