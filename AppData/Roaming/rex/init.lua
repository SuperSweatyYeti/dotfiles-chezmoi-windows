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


-- Agents pane: a narrow live list of AI agents on the left of the current tab.
-- Press again to close it.
rex.action{
  name     = "agents_pane",
  title    = "Toggle Agents Pane",
  category = "View",
  keywords = "agents status activity claude sidebar",
  run      = function(ctx, args)
    local sid = ctx and ctx.session_id
    if not sid then sid = rex.call("session.list").sessions[1].session_id end
    local view = rex.call("session.view", { session_id = sid })
    for _, w in ipairs(view.windows) do
      if w.window_id == view.active_window_id then
        for _, layer in ipairs(w.layers) do
          for _, b in ipairs(layer.blocks) do
            if b.label == "agents" then
              rex.call("block.close", { session_id = sid, block_id = b.block_id })
              return { closed = b.block_id }
            end
          end
        end
        -- Split the whole tab, not just the focused pane.
        local anchor = w.focused_block_id
        for _, layer in ipairs(w.layers) do
          if layer.kind == "tiled" and layer.layout then
            anchor = (layer.layout.split and layer.layout.split.split_id) or layer.layout.block_id or anchor
          end
        end
        return rex.call("session.new_split", {
          session_id = sid, anchor_id = anchor,
          direction = "horizontal", side = "before", ratio = 0.22, focus = false,
          layout = { block = {
            flavor  = "com.superlogical.terminal.shell",
            label   = "agents",
            options = { shell = "none", command = {
              "python.exe",
              os.getenv("APPDATA") .. [[\rex\agents_pane.py]] } },
          } },
        })
      end
    end
  end,
}
rex.bind("ctrl+alt+a", "agents_pane")

-- Ctrl+B also opens the command palette (as well as Ctrl+Shift+P)
rex.bind("ctrl+b", "client.palette.toggle")
