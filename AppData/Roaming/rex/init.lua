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
