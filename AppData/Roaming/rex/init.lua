-- Shell "profiles": each one is an action that opens a new tab running that shell.
-- Run from the command palette (search "New Tab"), a key binding, or `rex do <name>`.

-- Color schemes. Each shell sends its scheme to its own tab as it starts, so other tabs
-- keep the app's theme. To add one, copy an entry and change the colors.
local classic_palette = {  -- the original 16 Windows console colors
  "#000000", "#800000", "#008000", "#808000", "#000080", "#800080", "#008080", "#C0C0C0",
  "#808080", "#FF0000", "#00FF00", "#FFFF00", "#0000FF", "#FF00FF", "#00FFFF", "#FFFFFF",
}
local soft_palette = {  -- muted versions of the same colors, easier to read on blue
  "#0B1F3A", "#D98080", "#8FBF8F", "#D6BC7A", "#7FA6D9", "#B99AD0", "#7DBDC2", "#C3CBD8",
  "#7C8CA5", "#E89A9A", "#A8D3A2", "#E6D195", "#9DBEE8", "#CDB2E0", "#9AD2D6", "#E4E9F0",
}
local schemes = {
  powershell_blue = { fg = "#CDD5E1", bg = "#12294B", cursor = "#CDD5E1", palette = soft_palette },
  dos_black       = { fg = "#C0C0C0", bg = "#000000", cursor = "#C0C0C0", palette = classic_palette },
  ubuntu          = { fg = "#EEEEEC", bg = "#300A24", cursor = "#FFFFFF" },
}

-- The escape sequences that apply a scheme
local function colors(name)
  local c = schemes[name]
  local out = "\27]10;" .. c.fg .. "\7\27]11;" .. c.bg .. "\7\27]12;" .. c.cursor .. "\7"
  for i, color in ipairs(c.palette or {}) do
    out = out .. "\27]4;" .. (i - 1) .. ";" .. color .. "\7"
  end
  return out
end

local profile_commands = {}  -- action name -> startup command, reused when splitting

local function shell_profile(name, title, command, label)
  profile_commands[name] = command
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
      -- The app picks its own visible tab, so ask it to show the new one. Only for
      -- the palette and shortcuts: for `rex do` the app refuses unless Remote Control is on.
      if ctx.origin == "palette" or ctx.origin == "key" then
        rex.client.queue("session.select", {
          session_id = ctx.session_id or rex.session_id,
          window_id  = w.window_id,
        })
      end
      return { window_id = w.window_id }
    end,
  }
end

shell_profile("tab_pwsh",       "New Tab: PowerShell 7",          { "pwsh.exe", "-NoLogo", "-NoExit", "-Command", "$Host.UI.RawUI.WindowTitle = 'pwsh'" },       "pwsh powershell 7")
shell_profile("tab_powershell", "New Tab: Windows Powershell", { "powershell.exe", "-NoLogo", "-NoExit", "-Command", "$Host.UI.RawUI.WindowTitle = 'win pwsh'; [Console]::Write('" .. colors("powershell_blue") .. "')" }, "powershell windows 5.1")
shell_profile("tab_cmd",        "New Tab: Command Prompt",        { "cmd.exe", "/k", "<nul set /p =" .. colors("dos_black") },                   "cmd command prompt")
shell_profile("tab_wsl",        "New Tab: WSL",                   { "wsl.exe", "~", "-e", "sh", "-c", "printf %s '" .. colors("ubuntu") .. "'; exec $SHELL -l" },              "wsl linux ubuntu bash")

-- Splits keep the profile of the pane they come from: same shell, same colors.
-- Any other pane (PowerShell 7, SSH, remote hosts) gets Rex's normal split.
local split_profiles = {
  ["powershell.exe"] = "tab_powershell",
  ["cmd.exe"]        = "tab_cmd",
  ["wsl.exe"]        = "tab_wsl",
}

local function split_pane(ctx, direction)
  local command, cwd
  if ctx.block_id and not ctx.server then
    local p = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
    local child = p and p.child
    if child then
      command = profile_commands[split_profiles[(child.name or ""):lower()]]
      cwd = child.cwd
    end
  end
  if not command then
    rex.client.queue("pane.split." .. direction)
    return
  end
  local _, err = rex.session.new_split{
    anchor_id = ctx.block_id,
    direction = (direction == "left" or direction == "right") and "horizontal" or "vertical",
    side      = (direction == "left" or direction == "up") and "before" or "after",
    focus     = true,
    layout    = rex.layout.block{
      flavor  = "com.superlogical.terminal.shell",
      options = { command = command, shell = "none", cwd = cwd },
    },
  }
  if err ~= nil then error(err, 0) end
end

for _, direction in ipairs({ "left", "right", "up", "down" }) do
  rex.action{
    name     = "split_" .. direction,
    -- Direction first, so typing "right" in the palette matches the start of the title
    title    = direction:sub(1, 1):upper() .. direction:sub(2) .. " Split (Same Profile)",
    keywords = direction .. " split pane " .. direction,
    category = "Pane",
    run      = function(ctx, args) split_pane(ctx, direction) end,
  }
end
rex.bind("ctrl+d", "split_right")
rex.bind("ctrl+shift+d", "split_down")
rex.bind("ctrl+alt+1", "tab_pwsh")
rex.bind("ctrl+alt+2", "tab_powershell")
rex.bind("ctrl+alt+3", "tab_cmd")
rex.bind("ctrl+alt+4", "tab_wsl")

-- Paste with Ctrl+Shift+V only. Ctrl+V goes to the program in the terminal instead.
rex.unbind("ctrl+v")

-- Switch tabs
rex.bind("ctrl+shift+[", "client.tab.previous")
rex.bind("ctrl+shift+]", "client.tab.next")

-- Close the pane or the whole tab
rex.bind("ctrl+q", "pane.close")
rex.bind("ctrl+shift+q", "client.tab.close")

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
