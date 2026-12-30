# skarv

skarv is a tiling window manager for macOS with built-in shortcuts. It gives every window a place without overlaps, and you move, resize and focus windows from the keyboard. One app does the work of a window manager and a separate shortcut tool.

- Uses the desktops of macOS (Spaces) and works with System Integrity Protection on.
- Shortcuts run inside skarv, without starting a shell.
- One config file in TOML. Changes apply when you save.
- Written in Swift, without third-party packages.

> [!NOTE]
> skarv is new, and has only been tested on macOS 27.3. It starts on 27.0 and later, but older versions than 27.3 are at your own risk. Some features use private functions of macOS that Apple can change in any update.

## Install

There is no download yet. To build skarv you need Xcode 27.3 and a certificate for signing. Xcode makes one with a free Apple account, under Settings > Accounts > Manage Certificates.

1. Find the name of your certificate:

   ```sh
   security find-identity -v -p codesigning
   ```

2. Build and install. This puts the app in `~/Applications` and a link to its command in `~/.local/bin`, which must be in your `PATH`:

   ```sh
   git clone https://github.com/nilssonr/skarv.git
   cd skarv
   SKARV_SIGNING_IDENTITY='Apple Development: ...' scripts/install.sh
   ```

   Always use the same certificate. macOS ties the permission to it.

3. Stop other window managers and keep them from starting at login. skarv doesn't arrange windows while one is running.

4. Start skarv, now and at every login:

   ```console
   $ skarv service install
   skarv is running, and starts at login and after a crash
   ```

To update, run `git pull` and `scripts/install.sh` again.

## Permission

skarv opens a window that shows where to give the permission. On macOS 27.3:

1. Open **System & App Protection Override** in System Settings.
2. Click the add button and choose skarv.
3. Choose **Override System Protections**.

macOS warns that skarv will be able to read and control everything. It has no smaller permission that covers the windows of all apps. skarv uses it to find, focus, move and resize windows, and to notice when you hold fn and drag one or press left shift twice.

skarv doesn't record what you type. macOS tells it about your shortcuts, not about other keys. There are two exceptions: during fn + drag it watches for Escape, and after left shift it receives the next key, to tell a double press from a capital letter.

## Config

skarv reads `~/.config/skarv/skarv.toml`, and works without it. [skarv.example.toml](skarv.example.toml) explains every setting. This is enough to start:

```toml
[shortcuts]
"cmd+alt+return" = { open = "Terminal", new = true }

"alt+h" = "focus west"
"alt+j" = "focus south"
"alt+k" = "focus north"
"alt+l" = "focus east"

"alt+shift+h" = "warp west"
"alt+shift+j" = "warp south"
"alt+shift+k" = "warp north"
"alt+shift+l" = "warp east"

"lctrl+alt+h" = "resize west 50"
"lctrl+alt+j" = "resize south 50"
"lctrl+alt+k" = "resize north 50"
"lctrl+alt+l" = "resize east 50"
"lctrl+alt+e" = "balance"

"alt+shift+space" = "toggle float"
"alt+f" = "toggle zoom"
"alt+shift+f" = "toggle fullscreen"

"alt+shift+1" = "move to desktop 1"
"alt+shift+2" = "move to desktop 2"
```

With a mistake in the file, a message says which line is wrong, and the settings from before stay:

> ~/.config/skarv/skarv.toml, line 2: "focus wset" for "alt+h": "wset" isn't a direction. Use west, south, north or east. Correct it and save the file. Until then skarv uses the default settings.

## Use

| To | Do this |
|---|---|
| see all your shortcuts | press left shift twice; the same again or Escape closes them |
| move a window | hold fn and drag it; drop it on another one to swap them |
| resize a window | hold fn + shift and drag, or fn and drag with the right button |
| cancel a drag | press Escape |

## tmux and nvim

With `navigate`, the same keys go through the splits of nvim, the panes of tmux and the windows of skarv:

```toml
"lctrl+h" = "navigate west"
"lctrl+j" = "navigate south"
"lctrl+k" = "navigate north"
"lctrl+l" = "navigate east"
```

In a terminal that runs tmux, skarv passes the key on. tmux goes to the next pane, and calls skarv when there is none. Add this to your `tmux.conf`, below the line that loads your plugins:

```tmux
%hidden is_vim="ps -o state= -o comm= -t '#{pane_tty}' | grep -iqE '^[^TXZ ]+ +(\\S+/)?g?(view|n?vim|fzf)(diff)?$'"
bind -n C-h if-shell "$is_vim" { send-keys C-h } { if-shell -F '#{pane_at_left}' { run-shell -b '~/.local/bin/skarv navigate west' } { select-pane -L } }
bind -n C-j if-shell "$is_vim" { send-keys C-j } { if-shell -F '#{pane_at_bottom}' { run-shell -b '~/.local/bin/skarv navigate south' } { select-pane -D } }
bind -n C-k if-shell "$is_vim" { send-keys C-k } { if-shell -F '#{pane_at_top}' { run-shell -b '~/.local/bin/skarv navigate north' } { select-pane -U } }
bind -n C-l if-shell "$is_vim" { send-keys C-l } { if-shell -F '#{pane_at_right}' { run-shell -b '~/.local/bin/skarv navigate east' } { select-pane -R } }
bind -T copy-mode-vi C-h if-shell -F '#{pane_at_left}' { run-shell -b '~/.local/bin/skarv navigate west' } { select-pane -L }
bind -T copy-mode-vi C-j if-shell -F '#{pane_at_bottom}' { run-shell -b '~/.local/bin/skarv navigate south' } { select-pane -D }
bind -T copy-mode-vi C-k if-shell -F '#{pane_at_top}' { run-shell -b '~/.local/bin/skarv navigate north' } { select-pane -U }
bind -T copy-mode-vi C-l if-shell -F '#{pane_at_right}' { run-shell -b '~/.local/bin/skarv navigate east' } { select-pane -R }
```

If you use nvim, add this to its config:

```lua
-- Without this, vim-tmux-navigator takes the keys back when it loads.
vim.g.tmux_navigator_no_mappings = 1

for key, to in pairs({
    h = { "left", "-L", "west" },
    j = { "bottom", "-D", "south" },
    k = { "top", "-U", "north" },
    l = { "right", "-R", "east" },
}) do
    vim.keymap.set("n", "<C-" .. key .. ">", function()
        local before = vim.api.nvim_get_current_win()
        vim.cmd.wincmd(key)
        local pane = vim.env.TMUX_PANE
        if vim.api.nvim_get_current_win() ~= before or not pane then return end
        local skarv = "run-shell -b '~/.local/bin/skarv navigate " .. to[3] .. "'"
        vim.system({ "tmux", "if-shell", "-F", "-t", pane, "#{pane_at_" .. to[1] .. "}", skarv, "select-pane -t " .. pane .. " " .. to[2] })
    end)
end
```

- **vim-tmux-navigator:** these lines replace its keys, which go back to the first pane after the last one.
- **Copy mode with emacs keys:** tmux uses these unless `mode-keys` is `vi`. Then write `copy-mode` instead of `copy-mode-vi` in the last four lines.
- **What you give up:** outside tmux, these keys always go to another window, so ctrl+l doesn't clear the shell. They still work with right ctrl.
- **Not included:** tmux on another computer over ssh, nvim outside tmux, and a tmux server with its own socket (`tmux -L`), where the pane on the near side isn't selected. With `pane-scrollbars` on, tmux doesn't see that a pane is at the side with the scrollbar, so the keys don't leave tmux there.
- **Terminals with several windows or tabs in one process:** skarv can't tell which of them runs tmux, so all of them get the key, and the pane on the near side may not be selected. In Ghostty, windows opened with `new = true` have their own process.

## Commands

Every action in the config is also a command, such as `skarv focus west` or `skarv move to desktop 2`. A command prints nothing when it worked.

| Command | What it does |
|---|---|
| `skarv focus west` | goes to the nearest window in a direction: `west`, `south`, `north` or `east` |
| `skarv navigate west` | the same, but comes into tmux [at the nearest pane](#tmux-and-nvim) |
| `skarv warp west` | moves the window beside its neighbor in that direction |
| `skarv resize west 50` | moves an edge of the window by 50 points |
| `skarv balance` | gives all windows on the desktop the same space |
| `skarv toggle float` | takes the window out of the layout, or puts it back |
| `skarv toggle zoom` | makes the window fill the desktop, or puts it back |
| `skarv toggle fullscreen` | uses the full screen of macOS, or leaves it |
| `skarv move to desktop 2` | sends the window to another desktop of the same display |
| `skarv status` | says what skarv is doing, and what is wrong |
| `skarv config check` | says whether the config file is correct |
| `skarv service install` | starts skarv now, at login and after a crash |
| `skarv service uninstall` | stops skarv, and doesn't start it at login anymore |
| `skarv quit` | stops skarv until the next login, or until you open it |
| `skarv --version` | prints the version |

If something doesn't work, start with `skarv status`. Here another window manager is still running:

```console
$ skarv status
skarv 0.1.0 is running
macOS: Version 27.3 (Build 26C62)
Permission: full access
Config: using the default settings, because there is no config file. Create ~/.config/skarv/skarv.toml, for example from https://github.com/nilssonr/skarv/blob/main/skarv.example.toml
Problem: yabai is running, so skarv doesn't arrange windows. Quit yabai, and keep it from starting at login. Or stop skarv with `skarv quit`.
Arranging windows: no, because yabai is running
Windows on screen: 1
```

## Known limits

- **Moving a window to another desktop:** if its app has only one window, it moves without switching desktops. If it has more, the screen switches along with the window, because macOS can't move just one of them otherwise.
- **Left and right ctrl:** with `lctrl` in a shortcut, the same keys with right ctrl still reach your apps, but don't repeat while you hold them.
- **Windows with a minimum size:** when there isn't room for all of them, they overlap.
- **Tabs:** all tabs of a window share one place. Tested in Finder and Safari, but not in Terminal and Ghostty, where a tab may get a place of its own.
- **Several displays:** each display has its own layout, but this hasn't been tested yet.
- **JetBrains editors:** pressing shift twice also opens Search Everywhere there. Set another key under `[cheatsheet]`, or `"none"`.
- **Password fields:** while one is active, macOS may hold back shortcuts.

## Uninstall

```sh
skarv service uninstall
skarv quit
rm -r ~/Applications/skarv.app ~/.local/bin/skarv ~/Library/Application\ Support/skarv
```

`skarv quit` says that skarv isn't running if the first command already stopped it. Your config stays in `~/.config/skarv`. Remove skarv from **System & App Protection Override** in System Settings too.

## License

[MIT](LICENSE)
