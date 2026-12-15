-- Shell "profiles": each one is an action that opens a new tab running that shell.
-- Run from the command palette (search "New Tab"), a key binding, or `rex do <name>`.

local function shell_profile(name, title, command, label)
  rex.action{
    name     = name,
    title    = title,
    category = "Profiles",
    keywords = label .. " shell profile terminal",
    run      = function(ctx, args)
      local w, err = rex.session.new_window{
        layout = rex.layout.block{
          flavor  = "com.superlogical.terminal.shell",
          options = { command = command, shell = "none" },
        },
      }
      if err ~= nil then error(err, 0) end
      return { window_id = w.window_id }
    end,
  }
end

shell_profile("tab_pwsh",       "New Tab: PowerShell 7",          { "pwsh.exe", "-NoLogo", "-NoExit", "-Command", "$Host.UI.RawUI.WindowTitle = 'pwsh'" },       "pwsh powershell 7")
shell_profile("tab_powershell", "New Tab: Windows Powershell", { "powershell.exe", "-NoLogo", "-NoExit", "-Command", "$Host.UI.RawUI.WindowTitle = 'win pwsh'" }, "powershell windows 5.1")
shell_profile("tab_cmd",        "New Tab: Command Prompt",        { "cmd.exe" },                   "cmd command prompt")
shell_profile("tab_wsl",        "New Tab: WSL",                   { "wsl.exe", "~" },              "wsl linux ubuntu bash")

rex.bind("ctrl+alt+1", "tab_pwsh")
rex.bind("ctrl+alt+2", "tab_powershell")
rex.bind("ctrl+alt+3", "tab_cmd")
rex.bind("ctrl+alt+4", "tab_wsl")

-- Switch tabs
rex.bind("ctrl+shift+[", "client.tab.previous")
rex.bind("ctrl+shift+]", "client.tab.next")

-- Ctrl+B also opens the command palette (as well as Ctrl+Shift+P)
rex.bind("ctrl+b", "client.palette.toggle")

-- Session picker (Ctrl+K is used for moving between panes)
rex.bind("ctrl+shift+k", "session.switch")

-- Ctrl+H/J/K/L moves between panes, and works together with Neovim.
-- The key goes to the program instead when:
--   * the tab has only one pane, so Ctrl+L still clears the screen and so on
--   * Neovim/Vim is running in the pane (it calls `rex focus` at its edge split)
--   * a full-screen program is running through WSL or SSH, as that may be Neovim
local function is_vim(name)
  name = (name or ""):lower():gsub("%.exe$", "")
  return name == "nvim" or name == "vim" or name == "vi" or name == "gvim"
end

local function navigate(ctx, letter, direction)
  local sid  = ctx.session_id or rex.session_id
  local view = rex.call("session.view", { session_id = sid })
  local block, count = nil, 0
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == view.active_window_id then
      block = w.focused_block_id
      for _, layer in ipairs(w.layers or {}) do count = count + #(layer.blocks or {}) end
    end
  end
  if not block then return end

  local function method(name)
    local ok, r = pcall(rex.call, "block.method",
      { session_id = sid, block_id = block, method = name })
    return ok and r or nil
  end

  local pass = count < 2
  if not pass then
    local p    = method("process")
    local name = p and p.foreground and p.foreground.name or ""
    pass = is_vim(name)
    if not pass and (name:match("^wsl") or name:match("^ssh")) then
      local m = method("modes")
      pass = m ~= nil and m.screen == "alternate"
    end
  end

  if pass then
    -- Sent straight to the program, so it doesn't trigger these shortcuts again.
    -- block.event also works on hosts with an older Rex, unlike the input method.
    for _, action in ipairs({ "press", "release" }) do
      rex.call("block.event", {
        session_id = sid,
        block_id   = block,
        event      = { type = "key", payload = {
          key = "key_" .. letter, mods = "ctrl", consumed_mods = "", text = "",
          unshifted_codepoint = letter:byte(), action = action,
        } },
      })
    end
  else
    rex.call("session.focus_direction", { session_id = sid, direction = direction })
  end
end

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.action{
    name     = "navigate_" .. direction,
    title    = "Navigate " .. direction:sub(1, 1):upper() .. direction:sub(2) .. " (Panes and Neovim)",
    category = "Pane",
    run      = function(ctx, args) navigate(ctx, key, direction) end,
  }
  rex.bind("ctrl+" .. key, "navigate_" .. direction)
end
