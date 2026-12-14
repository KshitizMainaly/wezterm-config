local wezterm = require("wezterm")
local act = wezterm.action
local config = wezterm.config_builder()

-- =========================
-- Theme persistence
-- theme.txt: line 1 = scheme name, lines 2-6 = cached tab bar colors
-- (bar bg, active bg, active fg, inactive bg, inactive fg).
-- Colors are derived once when a theme is picked, so normal startup never
-- loads the ~1100-entry builtin scheme table (~60ms).
-- =========================
local THEME_FILE = wezterm.config_dir .. "/theme.txt"
local DEFAULT_THEME = "rose-pine-moon"

local function hex(c)
  local r, g, b = c:srgba_u8()
  return string.format("#%02x%02x%02x", r, g, b)
end

-- Derive tab bar colors from a scheme so the bar matches every theme (light or dark)
local function tab_colors_for(name)
  local s = wezterm.color.get_builtin_schemes()[name]
  if not s then return nil end
  local bg = wezterm.color.parse(s.background)
  local _, _, lightness = bg:hsla()
  local raised = lightness < 0.5 and bg:lighten(0.12) or bg:darken(0.12)
  -- First accent that is readable against the background
  local accent = s.foreground
  for _, c in ipairs({ s.ansi[5], s.brights[5], s.ansi[6], s.ansi[3] }) do
    if c and wezterm.color.parse(c):contrast_ratio(bg) >= 3 then
      accent = c; break
    end
  end
  return { hex(bg), hex(wezterm.color.parse(accent)), hex(bg), hex(raised), hex(wezterm.color.parse(s.foreground)) }
end

local function read_theme()
  local f = io.open(THEME_FILE, "r")
  if not f then return {} end
  local lines = {}
  for line in f:lines() do
    line = line:gsub("%s+$", "")
    if #line > 0 then lines[#lines + 1] = line end
  end
  f:close()
  return lines
end

local function save_theme(name, colors)
  local f = io.open(THEME_FILE, "w")
  if f then
    f:write(table.concat({ name, table.unpack(colors) }, "\n")); f:close()
  end
end

local saved = read_theme()
local theme = saved[1] or DEFAULT_THEME
local tab = #saved >= 6 and { table.unpack(saved, 2, 6) } or nil
if not tab then
  -- One-time migration (old single-line theme.txt or first run)
  tab = tab_colors_for(theme)
  if tab then save_theme(theme, tab) end
end
tab = tab or { "#1e1e2e", "#cba6f7", "#1e1e2e", "#585b70", "#cdd6f4" }

-- =========================
-- Clean Tab Titles (Microsecond fast, no lag)
-- =========================
wezterm.on("format-tab-title", function(tab, tabs, panes, config, hover, max_width)
  -- 1. If you manually renamed the tab (Leader+r), always show that instantly
  if tab.tab_title and #tab.tab_title > 0 then
    return { { Text = " " .. tab.tab_title .. " " } }
  end

  -- 2. Otherwise, use the fast native title from the shell
  local title = tab.active_pane.title or ""
  -- If WezTerm is still loading the shell, it might say "wezterm.exe". Make it cleaner.
  if title:find("wezterm") or title == "" then
    title = "nu"
  end

  -- Keep it short to prevent layout recalculations
  if #title > 20 then title = title:sub(1, 19) .. "…" end

  -- Show index + title
  return { { Text = string.format(" %d: %s ", tab.tab_index + 1, title) } }
end)

-- =========================
-- Performance & Rendering
-- =========================
config.front_end = "WebGpu"
-- Nitro AN515-44 has no MUX: the panel is wired to the Radeon iGPU, so rendering on
-- the GTX 1650 adds a PCIe copy per frame and keeps the dGPU awake (battery drain).
config.webgpu_power_preference = "LowPower"
config.max_fps = 60             -- built-in panel is 60 Hz; frames above that are wasted
config.animation_fps = 1        -- minimum allowed; essentially disables animations
config.cursor_blink_rate = 0    -- no blink timer
config.scrollback_lines = 10000 -- room for long agy sessions (Leader+e opens it in nvim); a few MB, no speed cost
config.enable_scroll_bar = false
config.check_for_updates = false
config.use_resize_increments = true        -- prevent Neovim from aggressively redrawing on smooth window resizes
config.notification_handling = "NeverShow" -- completely disable all desktop notifications directly in WezTerm

-- Text rendering: fastest path
config.harfbuzz_features = { 'calt=0', 'clig=0', 'liga=0' } -- no ligature shaping
config.freetype_load_target = "Normal"                      -- Normal is fastest; Light/HorizontalLcd do extra work
config.freetype_render_target = "Normal"

-- Input: zero overhead
config.use_dead_keys = false
config.allow_win32_input_mode = true
config.send_composed_key_when_left_alt_is_pressed = false
config.send_composed_key_when_right_alt_is_pressed = false

-- Clickable URLs (Ctrl+click). Rules only run on lines as they are drawn, and the
-- result is cached per line, so the cost is negligible.
config.hyperlink_rules = wezterm.default_hyperlink_rules()

-- =========================
-- Window & Appearance
-- =========================
config.window_decorations = "RESIZE"
config.default_prog = { "nu" }
config.font = wezterm.font("Monoid Nerd Font") -- single font = no fallback chain lookup
config.font_size = 12
config.color_scheme = theme
-- Brighten any text that is too faint for its background (dim/gray text from TUIs
-- like agy, white-on-light in light themes). Applied at draw time, no Lua cost.
config.text_min_contrast_ratio = 3.0
config.window_padding = { left = 8, right = 8, top = 8, bottom = 8 }
config.inactive_pane_hsb = {
  saturation = 0.9,
  brightness = 0.7,
}
config.hide_tab_bar_if_only_one_tab = false -- prevent jarring reflow when 1→2 tabs
config.tab_bar_at_bottom = true
config.use_fancy_tab_bar = false
config.tab_max_width = 48

-- SSH domain (kept — zero cost unless you actually connect)
config.ssh_domains = {
  {
    name = 'cpanel-alltop',
    remote_address = 'node2.webhostnepal.net',
    username = 'alltopgr',
  },
}

-- =========================
-- Cursor
-- =========================
config.default_cursor_style = "SteadyBar"
config.force_reverse_video_cursor = true

-- =========================
-- Tab Bar Colors (follow the active theme)
-- =========================
config.colors = {
  tab_bar = {
    background = tab[1],
    active_tab = { bg_color = tab[2], fg_color = tab[3] },
    inactive_tab = { bg_color = tab[4], fg_color = tab[5] },
    inactive_tab_hover = { bg_color = tab[4], fg_color = tab[2] },
    new_tab = { bg_color = tab[1], fg_color = tab[5] },
    new_tab_hover = { bg_color = tab[4], fg_color = tab[2] },
  },
}

-- =========================
-- Background image (Leader+o lists the wallpapers in background/; picking a theme
-- with Leader+T removes it). background.txt = path of a screen-sized copy in
-- .bg-cache/ (made once with ImageMagick) + the original, so WezTerm never decodes
-- a 24-megapixel photo (~100 MB) on each reload.
-- =========================
local BG_FILE = wezterm.config_dir .. "/background.txt"
local BG_DIR = wezterm.config_dir .. "/background"
local BG_CACHE = wezterm.config_dir .. "/.bg-cache"
local BG_DIM = 0.84 -- opacity of the theme-colored layer over the image: higher = dimmer image, more readable text
-- Glass (Windows 11 backdrop) instead of an image. GLASS_TINT = how much of the theme
-- background covers the glass: higher = more readable text, lower = more see-through.
local GLASS = {
  Mica = "soft blur of your desktop wallpaper, cheap",
  Acrylic =
  "full frost: live blur of windows behind, some GPU"
}
-- Untinted glass over a bright wallpaper turns light grey and washes out text;
-- about half the theme color keeps it dark while the colors still glow through.
local GLASS_TINT = { Mica = 0.5, Acrylic = 0.6 }
-- No gif: animated backgrounds force constant redraws
local IMAGE_EXT = { png = true, jpg = true, jpeg = true, webp = true, bmp = true }

local function file_size(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local size = f:seek("end")
  f:close()
  return size
end

-- background.txt: "glass:Mica" / "glass:Acrylic", or a cached image path + its original
local bg_image, bg_source, bg_glass = (function()
  local f = io.open(BG_FILE, "r")
  if not f then return nil end
  local first, source = f:read("*l"), f:read("*l")
  f:close()
  local glass = first and first:match("^glass:(%a+)$")
  if glass and GLASS[glass] then return nil, nil, glass end
  if first and file_size(first) then return first, source end
end)()

if bg_glass then
  -- WebGpu and ANGLE (EGL) present an opaque surface on Windows, so the backdrop never
  -- shows through; native WGL OpenGL keeps the alpha channel. Only while glass is on,
  -- so images keep WebGpu. WezTerm must also run on the iGPU (NVIDIA Control Panel ->
  -- Integrated graphics): Optimus drops alpha copying dGPU frames to the panel = black.
  config.front_end = "OpenGL"
  config.prefer_egl = false
  config.win32_system_backdrop = bg_glass
  config.window_background_opacity = GLASS_TINT[bg_glass]
  -- Contrast is checked against the theme background, but the glass behind is lighter,
  -- so ask for more headroom to keep dim TUI text readable.
  config.text_min_contrast_ratio = 4.5
  config.win32_acrylic_accent_color = tab[1] -- Acrylic blends this in; match the theme
end

if bg_image then
  config.background = {
    {
      source = { File = bg_image },
      width = "Cover",
      height = "Cover",
      horizontal_align = "Center",
      vertical_align = "Middle",
      repeat_x = "NoRepeat",
      repeat_y = "NoRepeat"
    },
    { source = { Color = tab[1] }, width = "100%", height = "100%", opacity = BG_DIM },
  }
end

local function set_background(window, pane, src)
  local name = src:match("([^/\\]+)%.%w+$"):gsub("[^%w_-]", "_")
  local cached = BG_CACHE .. "/" .. name .. "-" .. (file_size(src) or 0) .. ".jpg"
  if not file_size(cached) then
    -- Fails harmlessly once the folder exists; cmd's mkdir needs backslashes
    wezterm.run_child_process({ "cmd.exe", "/c", "mkdir", (BG_CACHE:gsub("/", "\\")) })
    -- Cover-crop to the 1920x1080 panel: ~8 MB decoded instead of up to ~120 MB
    local ok = wezterm.run_child_process({ "magick", src, "-resize", "1920x1080^",
      "-gravity", "center", "-extent", "1920x1080", "-quality", "90", cached })
    if not ok then cached = src end -- no ImageMagick: use the original
  end
  local f = io.open(BG_FILE, "w")
  if f then
    f:write(cached .. "\n" .. src); f:close()
  end
  window:perform_action(act.ReloadConfiguration, pane)
end

-- Built when Leader+o is pressed, so the folder is only read then (zero startup cost)
local function background_picker(window, pane)
  local choices = {}
  if bg_image or bg_glass then
    table.insert(choices,
      { id = "__none__", label = "✕ Remove background (back to plain theme)" })
  end
  for _, kind in ipairs({ "Mica", "Acrylic" }) do
    local mark = kind == bg_glass and "  ● current" or ""
    table.insert(choices, { id = "glass:" .. kind, label = "✦ Glass: " .. kind .. "  ·  " .. GLASS[kind] .. mark })
  end
  local ok, files = pcall(wezterm.read_dir, BG_DIR)
  for _, path in ipairs(ok and files or {}) do
    if IMAGE_EXT[(path:match("%.(%w+)$") or ""):lower()] then
      local mark = path == bg_source and "  ● current" or ""
      table.insert(choices, { id = path, label = path:match("[^/\\]+$") .. mark })
    end
  end
  window:perform_action(act.InputSelector {
    title = "Background Image  (press / to filter)",
    choices = choices,
    action = wezterm.action_callback(function(win, p, id)
      if not id then return end
      if id == "__none__" then
        os.remove(BG_FILE)
        win:perform_action(act.ReloadConfiguration, p)
      elseif id:match("^glass:") then
        local f = io.open(BG_FILE, "w")
        if f then
          f:write(id); f:close()
        end
        win:perform_action(act.ReloadConfiguration, p)
      else
        set_background(win, p, id)
      end
    end),
  }, pane)
end

-- =========================
-- Theme picker list ({ name, hint }; a single entry is a section header)
-- =========================
local THEMES = {
  { "─── Light ───" },
  { "Catppuccin Latte", "white/beige" },
  { "Solarized Light (Gogh)", "yellow/beige" },
  { "Gruvbox light, medium (base16)", "warm beige" },
  { "One Light (Gogh)", "white/gray" },
  { "Github (Gogh)", "pure white" },
  { "Tokyo Night Light (Gogh)", "blueish white" },
  { "Rosé Pine Dawn (Gogh)", "warm rose/beige" },
  { "Everforest Light (Gogh)", "light green" },
  { "flexoki-light", "warm paper" },
  { "Ayu Light (Gogh)", "white/orange" },
  { "iceberg-light", "cool blue/white" },
  { "─── Dark ───" },
  { "Catppuccin Mocha", "dark gray/purple" },
  { "Catppuccin Macchiato", "medium gray" },
  { "Tokyo Night", "dark blue" },
  { "Dracula", "dark purple" },
  { "Gruvbox Dark (Gogh)", "warm brown/red" },
  { "Kanagawa (Gogh)", "dark blue/red" },
  { "Everforest Dark (Gogh)", "deep green" },
  { "Nord (Gogh)", "frost blue" },
  { "OneHalfDark", "dark gray" },
  { "Night Owl (Gogh)", "deep blue" },
  { "rose-pine-moon", "dark rose/plum" },
  { "Espresso (Gogh)", "dark brown" },
  { "Ayu Mirage (Gogh)", "dark blue/orange" },
  { "Solarized Dark (Gogh)", "dark teal" },
  { "Snazzy", "dark gray/cyan" },
  { "─── Vibrant / Colored ───" },
  { "cyberpunk", "neon pink/purple" },
  { "SynthWave (Gogh)", "deep purple/neon" },
  { "Matrix (terminal.sexy)", "hacker green" },
  { "Red Alert", "intense dark red" },
  { "Firewatch", "warm orange/red" },
  { "Cobalt2", "deep ocean blue/yellow" },
  { "Outrun Dark (base16)", "retrowave purple" },
  { "SeaShells", "deep sea blue" },
  { "─── Crazy ───" },
  { "Unikitty", "hot pink background" },
  { "Borland", "DOS blue + yellow" },
  { "Cyberdyne", "neon green on indigo" },
  { "Purple Rain", "deep purple" },
  { "Laser", "neon magenta text" },
  { "Neon", "electric cyan" },
  { "Homebrew", "green phosphor" },
  { "Sugarplum", "navy + candy pink" },
  { "Ubuntu", "aubergine" },
  { "Fairyfloss", "pastel purple" },
  { "Sakura", "pink blossom" },
  { "Aurora", "amber glow" },
  { "Synthwave Alpha (Gogh)", "synth purple" },
  { "Vaughn", "indigo night" },
}
-- Everything from the Vibrant header down is fair game for "surprise me"
local WILD, in_wild = {}, false
local theme_choices = { { id = "__random__", label = "★ Surprise me  ·  random vibrant/crazy theme" } }
for _, t in ipairs(THEMES) do
  if t[2] then
    local mark = t[1] == theme and "  ● current" or ""
    table.insert(theme_choices, { id = t[1], label = t[1] .. "  ·  " .. t[2] .. mark })
    if in_wild and t[1] ~= theme then table.insert(WILD, t[1]) end
  else
    table.insert(theme_choices, { id = "__sep__", label = t[1] })
    in_wild = in_wild or t[1]:find("Vibrant") ~= nil
  end
end

-- =========================
-- Leader Key
-- =========================
config.leader = { key = "Space", mods = "CTRL", timeout_milliseconds = 1000 }

-- =========================
-- Command output helpers (need the shell's OSC 133 prompt markers: nushell has them
-- on; WSL bash sources WezTerm's shell-integration script)
-- =========================
local previous_prompt = act.CopyMode { MoveBackwardZoneOfType = "Prompt" }
local next_prompt = act.CopyMode { MoveForwardZoneOfType = "Prompt" }

local function jump_to_previous_prompt(window, pane)
  local cursor_row = pane:get_cursor_position().y
  local zones = pane:get_semantic_zones("Prompt")
  local current_prompt_row
  for i = #zones, 1, -1 do
    local row = zones[i].start_y
    if row <= cursor_row then
      if not current_prompt_row then
        current_prompt_row = row
      elseif row < current_prompt_row then
        window:perform_action(act.ActivateCopyMode, pane)
        -- Wrapped input can place the shell cursor below the current prompt.
        if current_prompt_row < cursor_row then
          window:perform_action(previous_prompt, pane)
        end
        window:perform_action(act.Multiple {
          act.CopyMode "MoveToStartOfLine",
          previous_prompt,
        }, pane)
        return
      end
    end
  end
end

-- Leader+y: copy the most recent command's output (skips the empty zone of the
-- command line currently being typed)
local function copy_last_output(window, pane)
  local zones = pane:get_semantic_zones("Output")
  for i = #zones, 1, -1 do
    local text = pane:get_text_from_semantic_zone(zones[i])
    if text:match("%S") then
      window:copy_to_clipboard((text:gsub("%s+$", "")), "Clipboard")
      return
    end
  end
end

-- Leader+e: open this tab's whole scrollback in nvim (new tab, jumped to the end).
-- Always the Windows nvim (DefaultDomain), so it also works from WSL tabs.
local function scrollback_in_nvim(window, pane)
  local text = pane:get_lines_as_text(pane:get_dimensions().scrollback_rows)
  local path = (os.getenv("TEMP") or wezterm.home_dir) .. "\\wezterm-scrollback.txt"
  local f = io.open(path, "w")
  if not f then return end
  f:write((text:gsub("%s+$", "")))
  f:close()
  window:perform_action(act.SpawnCommandInNewTab {
    domain = "DefaultDomain",
    args = { "nvim", "+normal! G", path },
  }, pane)
end

-- =========================
-- Keybindings (lean — no session/mux callbacks)
-- =========================
config.keys = {
  -- Panes
  { mods = "LEADER",       key = "s",  action = act.PaneSelect { mode = "SwapWithActive" } },
  { mods = "LEADER",       key = "x",  action = act.CloseCurrentPane { confirm = false } },
  { mods = "LEADER",       key = "z",  action = act.TogglePaneZoomState },
  { mods = "LEADER",       key = "\\", action = act.SplitHorizontal { domain = "DefaultDomain" } },
  { mods = "LEADER",       key = "-",  action = act.SplitVertical { domain = "DefaultDomain" } },
  { mods = "LEADER",       key = "h",  action = act.ActivatePaneDirection("Left") },
  { mods = "LEADER",       key = "j",  action = act.ActivatePaneDirection("Down") },
  { mods = "LEADER",       key = "k",  action = act.ActivatePaneDirection("Up") },
  { mods = "LEADER",       key = "l",  action = act.ActivatePaneDirection("Right") },
  { mods = "LEADER|SHIFT", key = "h",  action = act.AdjustPaneSize { "Left", 22 } },
  { mods = "LEADER|SHIFT", key = "l",  action = act.AdjustPaneSize { "Right", 22 } },
  { mods = "LEADER|SHIFT", key = "j",  action = act.AdjustPaneSize { "Down", 22 } },
  { mods = "LEADER|SHIFT", key = "k",  action = act.AdjustPaneSize { "Up", 22 } },
  -- Tabs
  { mods = "LEADER",       key = "c",  action = act.SpawnTab("DefaultDomain") },
  { mods = "LEADER",       key = "b",  action = act.ActivateTabRelative(-1) },
  { mods = "LEADER",       key = "n",  action = act.ActivateTabRelative(1) },
  { mods = "LEADER",       key = "t",  action = act.ShowTabNavigator },
  -- Workspaces (built-in, no mux overhead)
  {
    mods = "LEADER",
    key = "a",
    action = act.PromptInputLine {
      description = "Workspace name:",
      action = wezterm.action_callback(function(window, pane, line)
        if line and #line > 0 then
          window:perform_action(act.SwitchToWorkspace { name = line }, pane)
        end
      end),
    }
  },
  { mods = "LEADER",       key = "w", action = act.ShowLauncherArgs { flags = "WORKSPACES" } },
  -- Clipboard / scrollback
  { mods = "CTRL|SHIFT",   key = "C", action = act.CopyTo("Clipboard") },
  { mods = "CTRL|SHIFT",   key = "V", action = act.PasteFrom("Clipboard") },
  { mods = "LEADER",       key = "[", action = act.ActivateCopyMode },
  -- Misc
  { mods = "LEADER",       key = "p", action = act.ActivateCommandPalette },
  { mods = "CTRL|SHIFT",   key = "R", action = act.ReloadConfiguration },
  { mods = "LEADER|SHIFT", key = "q", action = act.QuitApplication },
  -- Rename tab
  {
    mods = "LEADER",
    key = "r",
    action = act.PromptInputLine {
      description = "Rename tab",
      action = wezterm.action_callback(function(window, pane, line)
        if line then window:active_tab():set_title(line) end
      end),
    }
  },
  -- Theme picker (press / to filter). Saves to theme.txt and reloads, so every
  -- window — and the tab bar — switches together.
  {
    mods = "LEADER",
    key = "T",
    action = act.InputSelector {
      title = "Theme Picker",
      choices = theme_choices,
      action = wezterm.action_callback(function(window, pane, id)
        if not id or id == "__sep__" then return end
        if id == "__random__" then id = WILD[math.random(#WILD)] end
        local colors = tab_colors_for(id)
        if not colors then return end
        save_theme(id, colors)
        os.remove(BG_FILE) -- picking a theme also drops any background image
        window:perform_action(act.ReloadConfiguration, pane)
      end),
    }
  },
  -- Background image picker (wallpapers in background/, or any path)
  { mods = "LEADER", key = "o",         action = wezterm.action_callback(background_picker) },
  -- New tab in WSL Ubuntu (WezTerm's built-in WSL domain; opens in the Linux home dir)
  { mods = "LEADER", key = "u",         action = act.SpawnTab { DomainName = "WSL:Ubuntu-24.04" } },
  -- Command output: jump between commands, copy the last output, scrollback in nvim
  { mods = "ALT",    key = "UpArrow",   action = wezterm.action_callback(jump_to_previous_prompt) },
  { mods = "ALT",    key = "DownArrow", action = next_prompt },
  { mods = "LEADER", key = "y",         action = wezterm.action_callback(copy_last_output) },
  { mods = "LEADER", key = "e",         action = wezterm.action_callback(scrollback_in_nvim) },
}
local copy_mode_keys = wezterm.gui.default_key_tables().copy_mode
table.insert(copy_mode_keys, { mods = "ALT", key = "UpArrow", action = previous_prompt })
table.insert(copy_mode_keys, { mods = "ALT", key = "DownArrow", action = next_prompt })
config.key_tables = { copy_mode = copy_mode_keys }

-- Tabs 1-9
for i = 1, 9 do
  table.insert(config.keys, {
    key = tostring(i), mods = "LEADER", action = act.ActivateTab(i - 1),
  })
end

-- =========================
-- Misc
-- =========================
config.initial_cols = 140
config.initial_rows = 40
config.audible_bell = "Disabled"
config.window_close_confirmation = "NeverPrompt"

return config
