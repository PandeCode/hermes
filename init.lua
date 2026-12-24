vim.loader.enable()
for old, new in pairs({uri_from_bufnr = "from_buf", uri_from_fname = "from_fname", uri_to_bufnr = "to_buf", uri_to_fname = "to_fname"}) do
  local f
  do
    local t_1_ = vim
    if (nil ~= t_1_) then
      t_1_ = t_1_.uri
    else
    end
    if (nil ~= t_1_) then
      t_1_ = t_1_[new]
    else
    end
    f = t_1_
  end
  if f then
    vim[old] = f
  else
  end
end
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"
Fennel = nil
do
  local ok_3f, fennel = pcall(require, "fennel")
  if ok_3f then
    fennel.install()
    Fennel = fennel
  else
  end
end
package.preload["fnl.utils"] = package.preload["fnl.utils"] or function(...)
  local function curry(f, n, _3fargs)
    local args = (_3fargs or {n = 0})
    local function _6_(...)
      local inner = table.pack(...)
      local n_2a = (args.n + inner.n)
      do
        table.move(inner, 1, inner.n, (args.n + 1))
        inner["n"] = n_2a
      end
      table.move(args, 1, args.n, 1, inner)
      if (n_2a >= n) then
        return f((_G.unpack or table.unpack)(inner, 1, n_2a))
      else
        return curry(f, n, inner)
      end
    end
    return _6_
  end
  local function range_next_2a(_8_, x)
    local start = _8_[1]
    local _end = _8_[2]
    local step = _8_[3]
    if (step == 0) then
      if (start ~= _end) then
        return x
      else
        return nil
      end
    else
      local x0 = (x + step)
      if (((0 < step) and (x0 < _end)) or ((0 > step) and (x0 > _end))) then
        return x0
      else
        return nil
      end
    end
  end
  local function range(...)
    local start, _end, step
    do
      local case_12_, case_13_, case_14_ = select("#", ...), ...
      if (case_12_ == 0) then
        start, _end, step = 0, (1 / 0), 1
      elseif ((case_12_ == 1) and true) then
        local _3fend = case_13_
        start, _end, step = 0, _3fend, 1
      elseif ((case_12_ == 2) and true and true) then
        local _3fstart = case_13_
        local _3fend = case_14_
        start, _end, step = _3fstart, _3fend, 1
      else
        local _ = case_12_
        start, _end, step = ...
      end
    end
    return range_next_2a, {start, _end, step}, (start - step)
  end
  Utils = {}
  Utils.open_tmp_term = function(cmd, fb)
    vim.cmd(("botright split | terminal " .. cmd))
    local bufnr = vim.api.nvim_win_get_buf(0)
    vim.api.nvim_set_option_value("buflisted", false, {buf = bufnr})
    vim.api.nvim_set_option_value("bufhidden", "wipe", {buf = bufnr})
    local h = math.floor((vim.o.lines / 4))
    vim.cmd(("resize " .. h))
    vim.cmd("wincmd p")
    if (fb ~= nil) then
      return fb(bufnr)
    else
      return nil
    end
  end
  Utils.bind_term = function(bind, cmd, fb)
    local function _17_()
      return Utils.open_tmp_term(cmd, fb)
    end
    return vim.keymap.set("n", bind, _17_)
  end
  Utils.bind_job = function(bind, cmd)
    local function _18_()
      return vim.fn.jobstart({"sh", "-c", cmd})
    end
    return vim.keymap.set("n", bind, _18_)
  end
  Utils.bind_tmux = function(bind, cmd)
    return Utils.bind_job(bind, ("tmux split-window -l 10 '" .. cmd .. " && exit 0 || tmux last-pane & tmux copy-mode & cat'; tmux last-pane"))
  end
  Utils.bind_term("<leader>to", "tmux kill-pane -a")
  Utils.dir = vim.fs.dirname(debug.getinfo(1, "S").source:sub(2))
  Utils.snippet_escape = function(text)
    return (text:gsub("[\\$}]", "\\%0"))
  end
  Utils.snippet = function(ft, name, _3fdefaults)
    local file = (Utils.dir .. "/snippets/" .. ft .. ".json")
    local snippets = vim.json.decode(table.concat(vim.fn.readfile(file), "\n"))
    local body = table.concat(snippets[name].body, "\n")
    for n, text in pairs((_3fdefaults or {})) do
      local function _19_()
        return ("${" .. n .. ":" .. Utils.snippet_escape(text) .. "}")
      end
      body = body:gsub(("%${" .. n .. ":[^}]*}"), _19_, 1)
    end
    local function _20_()
      return Utils.snippet_escape(vim.fn.expand("%:t:r"))
    end
    return (body:gsub("%$TM_FILENAME_BASE", _20_))
  end
  Utils.flake_files = function(dir)
    local path
    local function _21_(_241)
      return (dir .. "/" .. _241)
    end
    path = _21_
    local missing
    local function _22_(_241)
      return (0 == vim.fn.filereadable(path(_241)))
    end
    missing = _22_
    local made = {}
    if (1 == vim.fn.isdirectory(dir)) then
      if missing("treefmt.toml") then
        vim.fn.writefile(vim.split((Utils.snippet("toml", "treefmt"):gsub("\n%$0$", "")), "\n"), path("treefmt.toml"))
        table.insert(made, "treefmt.toml")
      else
      end
      if missing(".envrc") then
        vim.fn.writefile({"use flake"}, path(".envrc"))
        table.insert(made, ".envrc")
      else
      end
      do
        local lines
        if missing(".gitignore") then
          lines = {}
        else
          lines = vim.fn.readfile(path(".gitignore"))
        end
        if not (vim.list_contains(lines, ".direnv/") or vim.list_contains(lines, ".direnv")) then
          table.insert(lines, ".direnv/")
          vim.fn.writefile(lines, path(".gitignore"))
          table.insert(made, ".direnv/ in .gitignore")
        else
        end
      end
      if (0 < #made) then
        return vim.notify(("made " .. table.concat(made, ", ")))
      else
        return nil
      end
    else
      return nil
    end
  end
  local function table_keys(tbl)
    local keys = {}
    local n = 0
    for key, _ in pairs(tbl) do
      n = (n + 1)
      keys[n] = key
    end
    return keys
  end
  local function def_ui(tbl, opts_3f)
    local function _29_(choice)
      if choice then
        return tbl[choice]()
      else
        return nil
      end
    end
    return vim.ui.select(table_keys(tbl), (opts_3f or {}), _29_)
  end
  local function cmd_for(name)
    return (vim.g[name] or vim.b[name])
  end
  Utils.set_qf = function(title, lines, efm, dir_3f)
    local function _31_()
      if dir_3f then
        return {title = title, lines = vim.list_extend({("Entering directory '" .. dir_3f .. "'")}, lines), efm = ("%DEntering directory '%f'," .. efm)}
      else
        return {title = title, lines = lines, efm = efm}
      end
    end
    vim.fn.setqflist({}, " ", _31_())
    local _32_
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for i, e in ipairs(vim.fn.getqflist()) do
        local val_28_
        if not (dir_3f and (i == 1)) then
          if (e.bufnr == 0) then
            e.valid = 0
          else
          end
          val_28_ = e
        else
          val_28_ = nil
        end
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      _32_ = tbl_26_
    end
    return vim.fn.setqflist({}, "r", {items = _32_})
  end
  Utils.build = function(on_ok, cmd_3f)
    local cmd = (cmd_3f or cmd_for("build_cmd"))
    local efm = vim.api.nvim_get_option_value("errorformat", {})
    if not cmd then
      if on_ok then
        return on_ok()
      else
        return nil
      end
    else
      vim.cmd("silent! wall")
      vim.notify(cmd)
      local function _37_(out)
        local output = (out.stdout .. out.stderr)
        Utils.set_qf(cmd, vim.split(output, "\n"), efm, cmd_for("build_dir"))
        if (out.code == 0) then
          vim.cmd.cclose()
          if on_ok then
            return on_ok()
          else
            return vim.notify((cmd .. " ok"))
          end
        elseif (0 == #vim.fn.getqflist()) then
          return vim.notify(output, vim.log.levels.ERROR)
        else
          return vim.cmd("botright copen")
        end
      end
      return vim.system({"sh", "-c", vim.fn.expandcmd(cmd)}, {text = true, cwd = cmd_for("build_dir")}, vim.schedule_wrap(_37_))
    end
  end
  local function trace_to_qf(term, title, efm)
    if vim.api.nvim_buf_is_valid(term) then
      Utils.set_qf(title, vim.api.nvim_buf_get_lines(term, 0, -1, false), efm, cmd_for("build_dir"))
      local _41_
      do
        local any = false
        for _, e in ipairs(vim.fn.getqflist()) do
          any = (any or (e.valid == 1))
        end
        _41_ = any
      end
      if _41_ then
        return vim.cmd("botright copen")
      else
        return nil
      end
    else
      return nil
    end
  end
  Utils.term_with_trace = function(cmd)
    local efm = vim.api.nvim_get_option_value("errorformat", {})
    local function _44_(term)
      local function _45_()
        if (0 ~= vim.v.event.status) then
          local function _46_()
            return trace_to_qf(term, cmd, efm)
          end
          return vim.schedule(_46_)
        else
          return nil
        end
      end
      return vim.api.nvim_create_autocmd("TermClose", {buffer = term, once = true, callback = _45_})
    end
    return Utils.open_tmp_term(cmd, _44_)
  end
  Utils.run = function()
    local function _48_()
      local cmd = cmd_for("run_cmd")
      if cmd then
        return Utils.term_with_trace(cmd)
      else
        return vim.notify("no run_cmd", vim.log.levels.WARN)
      end
    end
    return Utils.build(_48_)
  end
  Utils.test_at = {}
  Utils.test = function()
    local cmd = cmd_for("test_cmd")
    local find = Utils.test_at[vim.bo.filetype]
    local plan = ((find and find()) or {})
    local filter = cmd_for("test_filter")
    if plan.term then
      vim.cmd("silent! wall")
      return Utils.term_with_trace(plan.term)
    elseif not cmd then
      return vim.notify("no test_cmd", vim.log.levels.WARN)
    elseif (plan.name and filter) then
      return Utils.build(nil, (cmd .. " " .. filter .. (vim.fn.shellescape(plan.name):gsub("[%%#]", "\\%0"))))
    else
      return Utils.build(nil, cmd)
    end
  end
  local function _51_()
    return Utils.build()
  end
  vim.keymap.set("n", "<leader>mb", _51_)
  vim.keymap.set("n", "<leader>mr", Utils.run)
  vim.keymap.set("n", "<leader>mt", Utils.test)
  local function runner(cmd)
    local function _52_()
      vim.g.run_cmd = cmd
      return nil
    end
    return _52_
  end
  local function _53_()
    return def_ui({bind_nix = runner("nix-instantiate --show-trace --eval ./%"), bind_zig = runner("zig build run -freference-trace=10 -j$(nproc)"), bind_run = runner("make run"), bind_exe = runner("./%")})
  end
  return vim.keymap.set("n", "<leader>bb", _53_)
end
require("fnl.utils")
package.preload["fnl.options"] = package.preload["fnl.options"] or function(...)
  local function _54_()
    vim.bo.commentstring = "// %s"
    return nil
  end
  vim.api.nvim_create_autocmd("Filetype", {pattern = {"wgsl", "glsl"}, callback = _54_})
  vim.g.no_plugin_maps = true
  for _, plugin in ipairs({"netrwPlugin", "netrw", "gzip", "nvim_zip_plugin", "tar", "tarPlugin", "spellfile_plugin", "matchit"}) do
    vim.g[("loaded_" .. plugin)] = 1
  end
  for k, v in pairs({inccommand = "split", exrc = true, breakindent = true, number = true, relativenumber = true, termguicolors = true, cursorline = true, signcolumn = "yes", colorcolumn = "80", list = true, listchars = "tab:\226\134\146 ,lead:\194\183,trail:\194\183,nbsp:\226\144\163", pumblend = 20, winblend = 20, showmatch = true, scrolloff = 8, sidescrolloff = 8, laststatus = 3, expandtab = true, shiftwidth = 4, tabstop = 4, softtabstop = 4, smartindent = true, autoindent = true, smarttab = true, wrap = true, linebreak = true, formatlistpat = "^\\s*\\([-+*]\\|(\\?\\(\\d\\+[.)]\\|\\a)\\)\\)\\s\\+", formatoptions = "jcroqln", textwidth = 77, conceallevel = 1, virtualedit = "block", completeopt = "menu,menuone,noselect", hlsearch = true, incsearch = true, ignorecase = true, smartcase = true, gdefault = true, undofile = true, hidden = true, confirm = true, autoread = true, fileencoding = "utf-8", mouse = "a", updatetime = 100, timeoutlen = 500, ttimeoutlen = 10, history = 1000, cmdheight = 1, splitbelow = true, splitright = true, guifont = "FantasqueSansM Nerd Font:h14", guicursor = "n-v-c:block,i-ci-ve:ver25,r-cr:hor20,o:hor50,a:blinkwait700-blinkoff400-blinkon250-Cursor/lCursor,sm:block-blinkwait175-blinkoff150-blinkon175", visualbell = true, title = true, shortmess = "filnxtToOFIc", spell = true, spelllang = "en_us", synmaxcol = 240, redrawtime = 1000, wildignore = table.concat({"*.pyc", "*_build/*", "**/coverage/*", "**/Debug/*", "**/build/*", "**/node_modules/*", "**/.git/*", "*.aux", "*.bbl", "*.bcf", "*.blg", "*.fdb_latexmk", "*.fls", "*.run.xml", "*.synctex.gz", "*.toc", "*.DS_Store", "*.class", "*.out"}, ","), wildmode = "longest:full,full", wildmenu = true, backspace = "indent,eol,start", showcmd = true, ruler = true, backup = false, showmode = false, swapfile = false, writebackup = false}) do
    vim.o[k] = v
  end
  return nil
end
require("fnl.options")
package.preload["fnl.keymaps"] = package.preload["fnl.keymaps"] or function(...)
  local function n(a_2_auto, b_3_auto, c_4_auto)
    return vim.keymap.set("n", a_2_auto, b_3_auto, c_4_auto)
  end
  local function c(a_2_auto, b_3_auto, c_4_auto)
    return vim.keymap.set("c", a_2_auto, b_3_auto, c_4_auto)
  end
  local function i(a_2_auto, b_3_auto, c_4_auto)
    return vim.keymap.set("i", a_2_auto, b_3_auto, c_4_auto)
  end
  local function x(a_2_auto, b_3_auto, c_4_auto)
    return vim.keymap.set("x", a_2_auto, b_3_auto, c_4_auto)
  end
  local function a(a_2_auto, b_3_auto, c_4_auto)
    return vim.keymap.set({"n", "x", "o"}, a_2_auto, b_3_auto, c_4_auto)
  end
  local noremap = {noremap = true}
  local noremap_expr = {noremap = true, expr = true}
  local noremap_silent = {silent = true, noremap = true}
  do
    n("<esc>", "<cmd>nohlsearch<cr>")
    local function _55_()
      vim.cmd.edit("%")
      return pcall(vim.treesitter.start)
    end
    n("<leader>fe", _55_)
    n("<leader>fs", "<cmd>w<cr>")
    n("g.", "`.")
    n("<leader>co", "<cmd>copen<cr>")
    n("<leader>cc", "<cmd>cclose<cr>")
    n("<leader>re", "<cmd>reg<cr>")
    n("<leader>fw", "<cmd>noautocmd w<cr>")
    n("<leader>li", "<cmd>lsp info<cr>", noremap_silent)
    n("<leader>lq", "<cmd>lsp stop<cr>", noremap_silent)
    n("<leader>lr", "<cmd>lsp restart<cr>", noremap_silent)
    n("<leader>le", "<cmd>lsp enable<cr>", noremap_silent)
    n("<leader>ld", "<cmd>lsp disable<cr>", noremap_silent)
    n("<leader>me", vim.cmd.messages, nil)
    n("<leader>bp", vim.cmd.bp, noremap_silent)
    n("<leader>bn", vim.cmd.bn, noremap_silent)
    n("<leader>bo", "<cmd>%bd|e#<cr>", noremap_silent)
    n("<A-d>", vim.cmd.bd, noremap_silent)
    n("<leader>c<leader>", "<cmd>normal gcc<cr>", noremap_silent)
    x("<leader>c<leader>", "gc", {remap = true, silent = true})
    n("<leader>`", "<cmd>e#<cr>", noremap_silent)
    n("<leader>gf", "<cmd>e <cfile><cr>")
    n("<leader><F2>", ":%s/\\<<C-r><C-w>\\>/<C-r><C-w>/<Left>")
    local function _56_()
      if (vim.fn.mode() == "V") then
        return "^<C-v>I"
      else
        return "I"
      end
    end
    x("I", _56_, {expr = true})
    local function _58_()
      if (vim.fn.mode() == "V") then
        return "$<C-v>A"
      else
        return "A"
      end
    end
    x("A", _58_, {expr = true})
    n("<Home>", "(col('.') == matchend(getline('.'), '^\\s*')+1 ? '0' : '^')", noremap_expr)
    n("<End>", "(col('.') == match(getline('.'), '\\s*$') ? '$' : 'g_')", noremap_expr)
    x("<End>", "(col('.') == match(getline('.'), '\\s*$') ? '$h' : 'g_')", noremap_expr)
    n("gg", "gg0", noremap)
    a("G", "G<End>", noremap)
    n("<leader>w", "<c-w>", noremap)
    n("<leader>w|", "<cmd>vsplit<cr>", noremap)
    n("<leader>w_", "<cmd>split<cr>", noremap)
    n("<leader>j", ":<c-u>put!=repeat([''],v:count)<bar>']+1<cr>", noremap_silent)
    n("<leader>k", ":<c-u>put =repeat([''],v:count)<bar>'[-1<cr>", noremap_silent)
    n("<c-c>", "\"+y", noremap)
    x("<c-c>", "\"+y", noremap)
    n("<c-v>", "\"+p", noremap)
    i("<c-v>", "<c-r>+", noremap)
    c("<c-v>", "<c-r>+", noremap)
    n("<c-x>", "\"+dd", noremap)
    x("<c-x>", "\"+d", noremap)
    n("n", "nzzzv", noremap)
    n("N", "Nzzzv", noremap)
    n("J", "mzJ`z", noremap)
    i(",", ",<c-g>u", noremap)
    i(".", ".<c-g>u", noremap)
    i("!", "!<c-g>u", noremap)
    i("?", "?<c-g>u", noremap)
    n("<", "v<gv<ESC>", noremap)
    n(">", "v>gv<ESC>", noremap)
    x("<", "<gv", noremap)
    x(">", ">gv", noremap)
    x("`", "<ESC>`>a`<ESC>`<i`<ESC>", noremap)
    x("(", "<ESC>`>a)<ESC>`<i(<ESC>", noremap)
    x("'", "<ESC>`>a'<ESC>`<i'<ESC>", noremap)
    x("<c-{>", "<ESC>`>a}<ESC>`<i{<ESC>", noremap)
    x(")", "<ESC>`>a)<ESC>`<i(<ESC>", noremap)
    x("]", "<ESC>`>a]<ESC>`<i[<ESC>", noremap)
    x("<c-}>", "<ESC>`>a}<ESC>`<i{<ESC>", noremap)
    x("/", "<Esc>/\\%V")
    i("<c-f>", "<c-g>u<Esc>[s1z=gi<c-g>u", noremap)
  end
  return nil
end
require("fnl.keymaps")
package.preload["fnl.autocmds"] = package.preload["fnl.autocmds"] or function(...)
  local function _60_()
    local data = vim.fn.stdpath("data")
    local cwd = vim.fn.getcwd()
    cwd = (vim.fs.root(cwd, ".git") or cwd)
    local file = vim.fs.joinpath(data, "project_shada", vim.fn.sha256(cwd))
    vim.fn.mkdir(vim.fs.dirname(file), "p")
    return file
  end
  vim.opt.shadafile = _60_()
  local function _61_()
    local line = vim.fn.line
    if ((line("'\"") > 0) and (line("'\"") <= line("$"))) then
      vim.fn.execute("normal! g`\"")
    else
    end
    return nil
  end
  vim.api.nvim_create_autocmd("BufReadPost", {callback = _61_})
  local function _63_()
    return vim.hl.hl_op()
  end
  vim.api.nvim_create_autocmd("TextYankPost", {callback = _63_})
  local function _64_(args)
    if ((vim.bo[args.buf].buftype == "") and not args.match:find("://", 1, true)) then
      vim.fn.mkdir(vim.fn.fnamemodify(args.match, ":p:h"), "p")
    else
    end
    return nil
  end
  vim.api.nvim_create_autocmd("BufWritePre", {pattern = "*", callback = _64_})
  local function _66_()
    if vim.wo.relativenumber then
      vim.wo.relativenumber = false
      vim.w.rnu_insert = true
      return nil
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd("InsertEnter", {callback = _66_})
  local function _68_()
    if vim.w.rnu_insert then
      vim.wo.relativenumber = true
      vim.w.rnu_insert = nil
      return nil
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd("InsertLeave", {callback = _68_})
  local function _70_()
    if (vim.fn.argc() > 1) then
      vim.cmd("silent blast | silent bfirst")
      return nil
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd("VimEnter", {nested = true, callback = _70_})
  local function _72_()
    local filename = vim.fn.expand("%")
    vim.cmd("!git add %")
    return vim.notify(("Git added '" .. filename .. "'"))
  end
  vim.api.nvim_create_user_command("Gitadd", _72_, {})
  local function _73_()
    local filename = vim.fn.expand("%")
    vim.cmd("!chmod +x %")
    return vim.notify(("Given execution rights to '" .. filename .. "'"))
  end
  vim.api.nvim_create_user_command("Chmodx", _73_, {})
  local function _74_()
    return vim.cmd("!rm -f %")
  end
  vim.api.nvim_create_user_command("Rmf", _74_, {})
  for from, to in pairs({W = "w", Q = "q", WQ = "wq", Wq = "wq", WQA = "wqa", Wqa = "wqa", QA = "qa", Qa = "qa", E = "e", gitadd = "Gitadd", chmodx = "Chmodx", rmf = "Rmf", fnl = "Fnl"}) do
    local function _75_()
      if ((vim.fn.getcmdtype() == ":") and (vim.fn.getcmdline() == from)) then
        return to
      else
        return from
      end
    end
    vim.keymap.set("ca", from, _75_, {expr = true})
  end
  vim.diagnostic.config({virtual_text = true, virtual_lines = {current_line = true}, underline = true, update_in_insert = false})
  local og_virt_text = nil
  local function _77_()
    do
      local lines = vim.diagnostic.config().virtual_lines
      local lnum = (vim.api.nvim_win_get_cursor(0)[1] - 1)
      local hide_3f = ((type(lines) == "table") and lines.current_line and not vim.tbl_isempty(vim.diagnostic.get(0, {lnum = lnum})))
      if (hide_3f and (og_virt_text == nil)) then
        og_virt_text = vim.diagnostic.config().virtual_text
        vim.diagnostic.config({virtual_text = false})
      elseif (not hide_3f and (og_virt_text ~= nil)) then
        vim.diagnostic.config({virtual_text = og_virt_text})
        og_virt_text = nil
      else
      end
    end
    return nil
  end
  vim.api.nvim_create_autocmd({"CursorMoved", "DiagnosticChanged"}, {group = vim.api.nvim_create_augroup("diagnostic_only_virtlines", {}), callback = _77_})
  local function _79_(args)
    vim.b[args.buf]["typo_file"] = ((vim.fn.fnamemodify(args.match, ":p:h") == vim.fn.getcwd()) and (vim.fn.filereadable(args.match) == 0))
    return nil
  end
  vim.api.nvim_create_autocmd("BufWritePre", {pattern = {"f", "fe"}, callback = _79_})
  local function _80_(args)
    if vim.b[args.buf].typo_file then
      vim.fn.delete(args.match)
    else
    end
    return nil
  end
  vim.api.nvim_create_autocmd("BufWritePost", {pattern = {"f", "fe"}, callback = _80_})
  local function only_pdf_3f(pdf_buf)
    local only = true
    for _, b in ipairs(vim.fn.getbufinfo({buflisted = 1})) do
      only = (only and ((b.bufnr == pdf_buf) or ((b.name == "") and (b.changed == 0))))
    end
    return only
  end
  local function _82_(args)
    local pdf = vim.fn.fnamemodify(args.file, ":p")
    local src
    do
      local found = nil
      for _, ext in ipairs({".typ", ".md"}) do
        local or_83_ = found
        if not or_83_ then
          local f = (vim.fn.fnamemodify(pdf, ":r") .. ext)
          if (1 == vim.fn.filereadable(f)) then
            or_83_ = f
          else
            or_83_ = nil
          end
        end
        found = or_83_
      end
      src = found
    end
    if src then
      local function _86_()
        vim.cmd.edit(src)
        if vim.api.nvim_buf_is_valid(args.buf) then
          return vim.api.nvim_buf_delete(args.buf, {force = true})
        else
          return nil
        end
      end
      vim.schedule(_86_)
    else
    end
    if (not src and (1 == vim.fn.filereadable(pdf))) then
      local function _89_()
        vim.fn.jobstart({"zathura", pdf}, {detach = true})
        if only_pdf_3f(args.buf) then
          return vim.cmd("qa!")
        else
          return vim.api.nvim_buf_delete(args.buf, {force = true})
        end
      end
      vim.schedule(_89_)
    else
    end
    return nil
  end
  return vim.api.nvim_create_autocmd({"BufReadPre", "BufNewFile"}, {pattern = "*.pdf", callback = _82_})
end
require("fnl.autocmds")
if vim.nonnil then
  vim.F.if_nil = vim.nonnil
else
end
package.preload["fnl.plugins"] = package.preload["fnl.plugins"] or function(...)
  vim.cmd("packadd nvim.undotree")
  vim.cmd("packadd nvim.difftool")
  require("oil").setup((nil or {}))
  vim.keymap.set("n", "-", "<cmd>Oil<CR>", {noremap = true, desc = "Open Parent Directory"})
  vim.keymap.set("n", "<leader>-", "<cmd>Oil .<CR>", {noremap = true, desc = "Open nvim root directory"})
  local function _93_(args)
    if pcall(vim.treesitter.start, args.buf) then
      vim.bo[args.buf]["indentexpr"] = "v:lua.require'nvim-treesitter'.indentexpr()"
      return nil
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd("FileType", {group = vim.api.nvim_create_augroup("treesitter_start", {}), callback = _93_})
  local ts_ctx = require("treesitter-context")
  ts_ctx.setup({enable = true, multiwindow = true})
  local function _95_()
    if vim.wo.diff then
      return vim.cmd(("normal! " .. vim.v.count1 .. "[c"))
    else
      return ts_ctx.go_to_context(vim.v.count1)
    end
  end
  vim.keymap.set("n", "[c", _95_, {silent = true})
  local ts_obj = require("nvim-treesitter-textobjects")
  ts_obj.setup({select = {lookahead = true}, move = {set_jumps = true}})
  local ts_select = require("nvim-treesitter-textobjects.select")
  local ts_move = require("nvim-treesitter-textobjects.move")
  local ts_swap = require("nvim-treesitter-textobjects.swap")
  for key, capture in pairs({aa = "@parameter.outer", ia = "@parameter.inner", af = "@function.outer", ["if"] = "@function.inner", ac = "@class.outer", ic = "@class.inner"}) do
    local function _97_()
      return ts_select.select_textobject(capture, "textobjects")
    end
    vim.keymap.set({"x", "o"}, key, _97_)
  end
  for key, _98_ in pairs({["]m"] = {"goto_next_start", "@function.outer"}, ["]]"] = {"goto_next_start", "@class.outer"}, ["]M"] = {"goto_next_end", "@function.outer"}, ["]["] = {"goto_next_end", "@class.outer"}, ["[m"] = {"goto_previous_start", "@function.outer"}, ["[["] = {"goto_previous_start", "@class.outer"}, ["[M"] = {"goto_previous_end", "@function.outer"}, ["[]"] = {"goto_previous_end", "@class.outer"}}) do
    local move = _98_[1]
    local capture = _98_[2]
    local function _99_()
      return ts_move[move](capture, "textobjects")
    end
    vim.keymap.set({"n", "x", "o"}, key, _99_)
  end
  local function _100_()
    return ts_swap.swap_next("@parameter.inner")
  end
  vim.keymap.set("n", "<leader>a", _100_)
  local function _101_()
    return ts_swap.swap_previous("@parameter.inner")
  end
  vim.keymap.set("n", "<leader>A", _101_)
  vim.keymap.set("n", "<c-space>", "van", {remap = true})
  vim.keymap.set("x", "<c-space>", "an", {remap = true})
  vim.keymap.set("x", "<M-space>", "in", {remap = true})
  require("snacks").setup({bigfile = {enabled = true}, dashboard = {enabled = false}, explorer = {enabled = true}, indent = {enabled = true}, input = {enabled = true}, picker = {enabled = true}, notifier = {enabled = false}, quickfile = {enabled = true}, scope = {enabled = true}, scroll = {enabled = true}, statuscolumn = {enabled = true}, words = {enabled = true}})
  local function sk(c)
    local function _102_()
      return Snacks.picker[c]()
    end
    return _102_
  end
  local function _103_()
    return vim.cmd("Noice dismiss")
  end
  local function _104_()
    return vim.cmd("Noice snacks")
  end
  for _, v in ipairs({{"<leader>ff", sk("files"), "Find Files"}, {"<leader>fr", sk("grep"), "Grep"}, {"<leader>fm", sk("marks"), "Marks"}, {"<leader>fn", sk("man"), "Man"}, {"<leader><space>", sk("smart"), "Smart Find Files"}, {"<leader>fb", sk("buffers"), "Buffers"}, {"<leader>ch", sk("cliphist"), "cliphist"}, {"<leader>fll", sk("loclist"), "loclist"}, {"<leader>fq", sk("qflist"), "qflist"}, {"<leader>fld", sk("lsp_declarations"), "lsp_declarations"}, {"<leader>fle", sk("lsp_definitions"), "lsp_definitions"}, {"<leader>fli", sk("lsp_implementations"), "lsp_implementations"}, {"<leader>flr", sk("lsp_references"), "lsp_references"}, {"<leader>fls", sk("lsp_symbols"), "lsp_symbols"}, {"<leader>nh", _103_, "Notifier Hide"}, {"<leader>ns", _104_, "Notifier Show"}}) do
    vim.keymap.set("n", v[1], v[2], {desc = v[3]})
  end
  require("noice").setup(({lsp = {override = {["vim.lsp.util.convert_input_to_markdown_lines"] = true, ["vim.lsp.util.stylize_markdown"] = true}, signature = {enabled = false}, progress = {enabled = not vim.g.started_by_firenvim}}, presets = {command_palette = true, long_message_to_split = true, lsp_doc_border = true, bottom_search = false, inc_rename = false}} or {}))
  require("mini.icons").setup((nil or {}))
  require("mini.cursorword").setup((nil or {}))
  require("mini.pairs").setup((nil or {}))
  require("mini.align").setup((nil or {}))
  require("mini.move").setup((nil or {}))
  require("mini.splitjoin").setup((nil or {}))
  require("mini.trailspace").setup((nil or {}))
  local miniclue = require("mini.clue")
  require("mini.clue").setup(({triggers = {{mode = {"n", "x"}, keys = "<leader>"}, {mode = {"n", "x"}, keys = "<localleader>"}, {mode = "n", keys = "]"}, {mode = "n", keys = "["}, {mode = {"n", "x"}, keys = "g"}, {mode = {"n", "x"}, keys = "z"}, {mode = {"n", "x"}, keys = "<c-w>"}, {mode = "n", keys = "'"}, {mode = "n", keys = "`"}, {mode = {"n", "x"}, keys = "\""}}, clues = {miniclue.gen_clues.marks(), miniclue.gen_clues.registers(), miniclue.gen_clues.windows(), miniclue.gen_clues.z(), miniclue.gen_clues.g()}} or {}))
  local hipatterns = require("mini.hipatterns")
  local function _105_(_, _0, data)
    return MiniHipatterns.compute_hex_color_group(data.full_match:gsub("0x", "#"), "bg")
  end
  require("mini.hipatterns").setup(({highlighters = {fixme = {pattern = "%f[%w]()FIXME()%f[%W]", group = "MiniHipatternsFixme"}, error = {pattern = "%f[%w]()ERROR()%f[%W]", group = "MiniHipatternsFixme"}, err = {pattern = "%f[%w]()ERR()%f[%W]", group = "MiniHipatternsFixme"}, bug = {pattern = "%f[%w]()BUG()%f[%W]", group = "MiniHipatternsFixme"}, hack = {pattern = "%f[%w]()HACK()%f[%W]", group = "MiniHipatternsHack"}, warn = {pattern = "%f[%w]()WARN()%f[%W]", group = "MiniHipatternsHack"}, todo = {pattern = "%f[%w]()TODO()%f[%W]", group = "MiniHipatternsTodo"}, note = {pattern = "%f[%w]()NOTE()%f[%W]", group = "MiniHipatternsNote"}, info = {pattern = "%f[%w]()INFO()%f[%W]", group = "MiniHipatternsNote"}, base00 = {pattern = "base00", group = "GP_base00"}, base01 = {pattern = "base01", group = "GP_base01"}, base02 = {pattern = "base02", group = "GP_base02"}, base03 = {pattern = "base03", group = "GP_base03"}, base04 = {pattern = "base04", group = "GP_base04"}, base05 = {pattern = "base05", group = "GP_base05"}, base06 = {pattern = "base06", group = "GP_base06"}, base07 = {pattern = "base07", group = "GP_base07"}, base08 = {pattern = "base08", group = "GP_base08"}, base09 = {pattern = "base09", group = "GP_base09"}, base0A = {pattern = "base0A", group = "GP_base0A"}, base0B = {pattern = "base0B", group = "GP_base0B"}, base0C = {pattern = "base0C", group = "GP_base0C"}, base0D = {pattern = "base0D", group = "GP_base0D"}, base0E = {pattern = "base0E", group = "GP_base0E"}, base0F = {pattern = "base0F", group = "GP_base0F"}, hex_color = hipatterns.gen_highlighter.hex_color(), hex_num = {pattern = "0x%x%x%x%x%x%x%f[%X]", group = _105_, extmark_opts = {priority = 200}}}} or {}))
  local mini_s = require("mini.surround")
  local ts_input = mini_s.gen_spec.input.treesitter
  local function _106_()
    local n_star = MiniSurround.user_input("Number of * to find")
    local many_star = string.rep("%*", (tonumber(n_star) or 1))
    return {(many_star .. "().-()" .. many_star)}
  end
  local function _107_()
    local n_star = MiniSurround.user_input("Number of * to output")
    local many_star = string.rep("%*", (tonumber(n_star) or 1))
    return {left = many_star, right = many_star}
  end
  mini_s.setup({mappings = {add = "ys", delete = "ds", find = "", find_left = "", highlight = "", replace = "cs", update_n_lines = "", suffix_last = "", suffix_next = ""}, search_method = "cover_or_next", custom_surroundings = {f = {input = ts_input({outer = "@call.outer", inner = "@call.inner"})}, b = {input = ts_input({outer = "@block.outer", inner = "@block.inner"})}, [")"] = {output = {left = "( ", right = " )"}}, ["*"] = {input = _106_, output = _107_}}})
  vim.keymap.del("x", "ys")
  vim.keymap.set("x", "S", ":<C-u>lua MiniSurround.add('visual')<CR>", {silent = true})
  vim.keymap.set("n", "yss", "ys_", {remap = true})
  local function _108_()
    if (vim.bo.modifiable and not vim.b.autosaving) then
      MiniTrailspace.trim()
      return MiniTrailspace.trim_last_lines()
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd({"BufWritePre"}, {pattern = "*", callback = _108_})
  local hermes_dir = Utils.dir
  local function snippet_filetype()
    local parser = vim.treesitter.get_parser(0, nil, {error = false})
    local _let_110_ = vim.api.nvim_win_get_cursor(0)
    local row = _let_110_[1]
    local col = _let_110_[2]
    local range = {(row - 1), col, (row - 1), col}
    local fences = {dot = "dot", json5 = "wavedrom", typst = "typst"}
    local ft = vim.bo.filetype
    if parser then
      for lang, child in pairs(parser:children()) do
        if (fences[lang] and child:contains(range)) then
          ft = fences[lang]
        else
        end
      end
    else
    end
    return ft
  end
  local function _113_(ctx)
    local kind_icon, _, _0 = MiniIcons.get("lsp", ctx.kind)
    return kind_icon
  end
  local function _114_(ctx)
    local _, hl, _0 = MiniIcons.get("lsp", ctx.kind)
    return hl
  end
  local function _115_(ctx)
    local _, hl, _0 = MiniIcons.get("lsp", ctx.kind)
    return hl
  end
  require("blink.cmp").setup(({fuzzy = {implementation = "prefer_rust"}, keymap = {["<C-k>"] = {}}, signature = {enabled = true, window = {show_documentation = true}}, sources = {providers = {snippets = {opts = {search_paths = {(hermes_dir .. "/snippets")}, get_filetype = snippet_filetype}}}}, completion = {menu = {draw = {treesitter = {"lsp"}, columns = {{"kind_icon"}, {"label", "label_description", gap = 1}, {"kind"}}, components = {kind_icon = {text = _113_, highlight = _114_}, kind = {highlight = _115_}}}}, documentation = {auto_show = true}}} or {}))
  local parinfer_filetypes = {"racket", "lisp", "wat", "wasm", "fennel"}
  local function parinfer_apply()
    local function _116_()
      if vim.b.parinfer_on then
        return "ParinferOn"
      else
        return "ParinferOff"
      end
    end
    pcall(vim.cmd, _116_())
    vim.cmd.redrawstatus()
    return nil
  end
  local function parinfer_set(on)
    vim.b.parinfer_on = on
    return parinfer_apply()
  end
  local function parinfer_on()
    return parinfer_set(true)
  end
  local function parinfer_off()
    return parinfer_set(false)
  end
  local function parinfer_toggle()
    return parinfer_set(not vim.b.parinfer_on)
  end
  vim.keymap.set("n", "<leader>po", parinfer_on, {desc = "parinfer-on"})
  vim.keymap.set("n", "<leader>pf", parinfer_off, {desc = "parinfer-off"})
  vim.keymap.set("n", "<leader>pt", parinfer_toggle, {desc = "parinfer-toggle"})
  local function _117_()
    return parinfer_set(vim.tbl_contains(parinfer_filetypes, vim.bo.filetype))
  end
  vim.api.nvim_create_autocmd("FileType", {callback = _117_})
  vim.api.nvim_create_autocmd("BufEnter", {callback = parinfer_apply})
  local lz = require("lz.n")
  vim.filetype.add({extension = {agda = "agda", lagda = "agda"}, pattern = {[".*%.lagda%.%w+"] = "agda"}})
  local conjure_filetypes = {"fennel", "janet", "lisp", "lua", "racket", "scheme"}
  vim.g["conjure#filetypes"] = conjure_filetypes
  vim.g["conjure#mapping#doc_word"] = false
  vim.g["conjure#mapping#def_word"] = false
  local swank_job = nil
  Utils.swank_running = function()
    return (swank_job and (-1 == vim.fn.jobwait({swank_job}, 0)[1]))
  end
  local function swank_start()
    if not Utils.swank_running() then
      local port = (vim.g["conjure#client#common_lisp#swank#connection#default_port"] or "4005")
      local job
      local function _118_(_, code)
        swank_job = nil
        if (code ~= 0) then
          local function _119_()
            return vim.notify(("swank exited with " .. code), vim.log.levels.WARN)
          end
          return vim.schedule(_119_)
        else
          return nil
        end
      end
      job = vim.fn.jobstart({"sbcl", "--noinform", "--eval", "(require :asdf)", "--eval", "(asdf:load-system :swank)", "--eval", ("(swank:create-server :port " .. port .. " :dont-close t)")}, {on_exit = _118_})
      if (job > 0) then
        swank_job = job
        return nil
      else
        return vim.notify("sbcl did not start", vim.log.levels.ERROR)
      end
    else
      return nil
    end
  end
  vim.api.nvim_create_user_command("Swank", swank_start, {})
  local function _123_()
    return lz.trigger_load("nvim-dap")
  end
  local function _124_()
    return require("neogen").generate()
  end
  local function _125_()
    return require("neogen").setup((nil or {}))
  end
  return lz.load({{"zig.vim", ft = "zig"}, {"cornelis", ft = "agda"}, {"conjure", ft = conjure_filetypes}, {"rustaceanvim", ft = "rust", before = _123_}, {"vim-sleuth", event = {"BufReadPost", "BufNewFile"}}, {"vim-visual-multi", event = "DeferredUIEnter"}, {"vim-wordmotion", event = "DeferredUIEnter"}, {"refactoring.nvim", cmd = "Refactor"}, {"neogen", cmd = "Neogen", keys = {{"<leader>nf", _124_}}, after = _125_}})
end
require("fnl.plugins")
package.preload["fnl.theme"] = package.preload["fnl.theme"] or function(...)
  local stylix_dir = vim.fs.normalize("~/.config/stylix")
  local function get_base16()
    local ok_3f, val = pcall(dofile, (stylix_dir .. "/style.lua"))
    if ok_3f then
      return val
    else
      return {base00 = "#1a1b26", base01 = "#16161e", base02 = "#2f3549", base03 = "#444b6a", base04 = "#787c99", base05 = "#a9b1d6", base06 = "#cbccd1", base07 = "#d5d6db", base08 = "#c0caf5", base09 = "#a9b1d6", base0A = "#0db9d7", base0B = "#9ece6a", base0C = "#b4f9f8", base0D = "#2ac3de", base0E = "#bb9af7", base0F = "#f7768e"}
    end
  end
  local function is_dark(_hex)
    local hex = _hex:gsub("#", "")
    local r = tonumber(hex:sub(1, 2), 16)
    local g = tonumber(hex:sub(3, 4), 16)
    local b = tonumber(hex:sub(5, 6), 16)
    local brightness = ((0.2126 * r) + (0.7152 * g) + (0.0722 * b))
    return (brightness < 128)
  end
  local IsTransparent = false
  local function apply_theme(base16)
    require("mini.base16").setup({use_cterm = true, palette = base16})
    IsTransparent = false
    vim.cmd(("hi LineNr guifg=" .. base16.base0E))
    vim.cmd(("hi LspInlayHint guifg=" .. base16.base04))
    vim.cmd(("hi Comment guifg=" .. base16.base04))
    for group, color in pairs(base16) do
      local fg_color
      if is_dark(color) then
        fg_color = "#ffffff"
      else
        fg_color = "#000000"
      end
      vim.cmd(string.format("highlight GP_%s guifg=%s guibg=%s gui=NONE", group, fg_color, color))
    end
    return vim.api.nvim_exec_autocmds("ColorScheme", {})
  end
  apply_theme(get_base16())
  if vim.env.THEME_WATCH then
    local fse = vim.uv.new_fs_event()
    local function _128_(err, filename)
      if (not err and (filename == "style.lua")) then
        apply_theme(get_base16())
        return vim.notify("Switched Themes", vim.log.levels.INFO)
      else
        return nil
      end
    end
    vim.uv.fs_event_start(fse, stylix_dir, {}, vim.schedule_wrap(_128_))
    vim.notify(("Now watching " .. stylix_dir .. "/style.lua for external changes"), vim.log.levels.INFO)
  else
  end
  local function set_hl(gp, opt)
    return vim.api.nvim_set_hl(0, gp, opt)
  end
  local function ToggleBackground()
    local palette = require("mini.base16").config.palette
    if IsTransparent then
      set_hl("Normal", {fg = palette.base05, bg = palette.base00})
      set_hl("LineNr", {fg = palette.base0E, bg = palette.base00})
      set_hl("SignColumn", {fg = palette.base03, bg = palette.base00})
      set_hl("NonText", {fg = palette.base02, bg = palette.base00})
      IsTransparent = false
      return nil
    else
      set_hl("Normal", {bg = "NONE"})
      set_hl("LineNr", {fg = palette.base0E, bg = "NONE"})
      set_hl("SignColumn", {fg = palette.base03, bg = "NONE"})
      set_hl("NonText", {fg = palette.base02, bg = "NONE"})
      IsTransparent = true
      return nil
    end
  end
  return vim.keymap.set("n", "<LEADER>bt", ToggleBackground, {noremap = true, silent = true})
end
require("fnl.theme")
package.preload["fnl.statusline"] = package.preload["fnl.statusline"] or function(...)
  Statusline = {}
  local function esc(s)
    return (s:gsub("%%", "%%%%"))
  end
  local function set_highlights()
    vim.api.nvim_set_hl(0, "ParinferOn", {fg = MiniBase16.config.palette.base0B, bold = true})
    return vim.api.nvim_set_hl(0, "ParinferOff", {fg = MiniBase16.config.palette.base03})
  end
  set_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {callback = set_highlights})
  local function get_attached_clients()
    local buf_clients = vim.lsp.get_clients({bufnr = 0})
    if (#buf_clients == 0) then
      return "No client active"
    else
      local buf_ft = vim.bo.filetype
      local buf_client_names = {}
      local function add_name(name)
        if (not vim.endswith(name, "_no_show") and not vim.tbl_contains(buf_client_names, name)) then
          return table.insert(buf_client_names, name)
        else
          return nil
        end
      end
      for _, client in pairs(buf_clients) do
        add_name(client.name)
      end
      do
        local ok_3f, null_ls = pcall(require, "null-ls")
        if ok_3f then
          for _, source in ipairs(null_ls.get_sources()) do
            if source._validated then
              for ft_name, ft_active in pairs(source.filetypes) do
                if ((ft_name == buf_ft) and ft_active) then
                  add_name(source.name)
                else
                end
              end
            else
            end
          end
        else
        end
      end
      if (("lisp" == buf_ft) and Utils.swank_running()) then
        table.insert(buf_client_names, "swank")
      else
      end
      return ("[" .. esc(table.concat(buf_client_names, ", ")) .. "]")
    end
  end
  local function lsp()
    local count = {}
    local levels = {errors = "Error", warnings = "Warn", info = "Info", hints = "Hint"}
    for k, level in pairs(levels) do
      count[k] = vim.tbl_count(vim.diagnostic.get(0, {severity = level}))
    end
    local _138_
    if (count.errors ~= 0) then
      _138_ = ("%#" .. "DiagnosticError" .. "#" .. tostring(("\239\129\151 " .. count.errors)) .. "%*")
    else
      _138_ = ""
    end
    local _140_
    if (count.warnings ~= 0) then
      _140_ = ("%#" .. "DiagnosticWarn" .. "#" .. tostring(("\239\129\177 " .. count.warnings)) .. "%*")
    else
      _140_ = ""
    end
    local _142_
    if (count.hints ~= 0) then
      _142_ = ("%#" .. "DiagnosticHint" .. "#" .. tostring(("\239\129\154 " .. count.hints)) .. "%*")
    else
      _142_ = ""
    end
    local _144_
    if (count.info ~= 0) then
      _144_ = ("%#" .. "DiagnosticInfo" .. "#" .. tostring(("\239\129\153 " .. count.info)) .. "%*")
    else
      _144_ = ""
    end
    return (_138_ .. _140_ .. _142_ .. _144_ .. "%#Normal#")
  end
  local function git()
    local d = vim.b.gitsigns_status_dict
    if d then
      local _146_
      if (d.added and (d.added > 0)) then
        _146_ = ("%#" .. "GitSignsAdd" .. "#" .. tostring(("+ " .. d.added .. " ")) .. "%*")
      else
        _146_ = ""
      end
      local _148_
      if (d.changed and (d.changed > 0)) then
        _148_ = ("%#" .. "GitSignsChange" .. "#" .. tostring(("~ " .. d.changed .. " ")) .. "%*")
      else
        _148_ = ""
      end
      local _150_
      if (d.removed and (d.removed > 0)) then
        _150_ = ("%#" .. "GitSignsDelete" .. "#" .. tostring(("- " .. d.removed .. " ")) .. "%*")
      else
        _150_ = ""
      end
      return (("%#" .. "GitSignsAdd" .. "#" .. tostring((" \238\156\165 " .. esc(d.head))) .. "%*") .. " " .. _146_ .. _148_ .. _150_)
    else
      return ""
    end
  end
  local function fun()
    local lisp_3f = vim.tbl_contains({"racket", "lisp", "fennel", "scheme"}, vim.bo.filetype)
    local icon = MiniIcons.get("filetype", "scheme")
    if (1 == vim.g.parinfer_enabled) then
      return ("%#ParinferOn#" .. icon .. " ()%*")
    else
      if lisp_3f then
        return ("%#ParinferOff#" .. icon .. " ()%*")
      else
        return ""
      end
    end
  end
  local function selection_size(m)
    if vim.tbl_contains({"v", "V", "\22"}, m) then
      return (" c:" .. vim.fn.wordcount().visual_chars .. " l:" .. (1 + math.abs((vim.fn.line("v") - vim.fn.line(".")))))
    else
      return ""
    end
  end
  local function mode()
    local modes = {n = {"(\227\131\187_\227\131\187)", "base0D", "base00"}, i = {"(\227\129\163\226\128\162\204\128\207\137\226\128\162\204\129)\227\129\163", "base0B", "base00"}, v = {"(\225\151\146\225\151\168\225\151\149)", "base0E", "base00"}, V = {"(\225\151\146\225\151\168\225\151\149)\226\148\129", "base0E", "base00"}, ["\22"] = {"(\225\151\146\225\151\168\225\151\149)\226\150\136", "base0E", "base00"}, c = {"(\224\184\135 \226\128\162\204\128_\226\128\162\204\129)\224\184\135", "base0A", "base00"}, R = {"(\235\136\136_\235\136\136)", "base08", "base00"}}
    local m = vim.fn.mode()
    local p = MiniBase16.config.palette
    local _let_156_ = (modes[m] or {"?", "base05", "base00"})
    local text = _let_156_[1]
    local fg = _let_156_[2]
    local bg = _let_156_[3]
    vim.api.nvim_set_hl(0, "StatusLineMode", {fg = p[fg], bg = p[bg], bold = true})
    return ("%#StatusLineMode#" .. text .. selection_size(m) .. "%*")
  end
  local function recording()
    local reg = vim.fn.reg_recording()
    if (reg == "") then
      return ""
    else
      return ("%#" .. "WarningMsg" .. "#" .. tostring((" (\226\128\162_\226\128\162) @" .. reg)) .. "%*")
    end
  end
  local function searchcount()
    local ok_3f, sc
    if (vim.v.hlsearch == 1) then
      ok_3f, sc = pcall(vim.fn.searchcount, {maxcount = 999, timeout = 20})
    else
      ok_3f, sc = nil
    end
    if (ok_3f and sc.total and (sc.total > 0)) then
      local _160_
      do
        local case_159_ = sc.incomplete
        if (case_159_ == 1) then
          _160_ = "?"
        elseif (case_159_ == 2) then
          _160_ = (">" .. sc.maxcount)
        else
          local _ = case_159_
          _160_ = sc.total
        end
      end
      return ("%#Comment#[" .. sc.current .. "/" .. _160_ .. "]%*")
    else
      return ""
    end
  end
  local function wordcount()
    if vim.tbl_contains({"markdown", "text", "org"}, vim.bo.filetype) then
      return ("%#" .. "Comment" .. "#" .. tostring((" " .. vim.fn.wordcount().words .. "w")) .. "%*")
    else
      return ""
    end
  end
  local function pdf()
    local errors = vim.b.pdf_errors
    local tool = vim.b.pdf_tool
    if vim.b.pdf_build then
      local _167_
      if (errors > 0) then
        _167_ = ("%#" .. "DiagnosticError" .. "#" .. tostring((tool .. " " .. errors)) .. "%*")
      else
        _167_ = ("%#" .. "DiagnosticOk" .. "#" .. tostring(tool) .. "%*")
      end
      local _169_
      if vim.b.pdf_viewer then
        _169_ = "DiagnosticOk"
      else
        _169_ = "Comment"
      end
      local _171_
      if vim.b.pdf_auto then
        _171_ = ("%#" .. "DiagnosticInfo" .. "#" .. tostring(" auto") .. "%*")
      else
        _171_ = ""
      end
      return (_167_ .. " " .. ("%#" .. _169_ .. "#" .. tostring("zathura") .. "%*") .. _171_)
    else
      return ""
    end
  end
  local function nix_shell()
    local env = os.getenv("IN_NIX_SHELL")
    if env then
      local _174_
      do
        local pv_175_, pv_176_ = MiniIcons.get("os", "nixos")
        local icon_2_auto,hl_3_auto = pv_175_, pv_176_
        local _177_
        if hl_3_auto then
          _177_ = ("%#" .. hl_3_auto .. "#")
        else
          _177_ = ""
        end
        _174_ = (_177_ .. (icon_2_auto or "") .. "%*")
      end
      return (_174_ .. ("%#" .. "Comment" .. "#" .. tostring(env) .. "%*"))
    else
      return ""
    end
  end
  local function filename()
    local buf = vim.api.nvim_buf_get_name(0)
    local rel = vim.fn.fnamemodify(buf, ":~:.")
    local name = vim.fn.fnamemodify(buf, ":t")
    local dir = vim.fn.fnamemodify(rel, ":h")
    local icon, hl = MiniIcons.get("file", name)
    local _180_
    if (dir == ".") then
      _180_ = ""
    else
      _180_ = (esc(dir) .. "/")
    end
    local _182_
    if hl then
      _182_ = ("%#" .. hl .. "#")
    else
      _182_ = ""
    end
    local _184_
    if vim.bo.modified then
      _184_ = ("%#" .. "WarningMsg" .. "#" .. tostring("\226\151\143") .. "%*")
    else
      _184_ = ""
    end
    local _186_
    if vim.bo.readonly then
      _186_ = ("%#" .. "DiagnosticError" .. "#" .. tostring("\240\159\148\146") .. "%*")
    else
      _186_ = ""
    end
    return ("%#Comment#" .. _180_ .. "%*" .. (_182_ .. ((icon .. " " .. esc(name)) or "") .. "%*") .. " " .. _184_ .. _186_)
  end
  Statusline.active = function()
    local _188_
    do
      local pv_189_, pv_190_ = MiniIcons.get("file", vim.fn.expand("%"))
      local icon_2_auto,hl_3_auto = pv_189_, pv_190_
      local _191_
      if hl_3_auto then
        _191_ = ("%#" .. hl_3_auto .. "#")
      else
        _191_ = ""
      end
      _188_ = (_191_ .. (icon_2_auto or "") .. "%*")
    end
    return (mode() .. " " .. recording() .. " " .. git() .. " " .. filename() .. " " .. lsp() .. "%=" .. get_attached_clients() .. "%=" .. searchcount() .. " " .. pdf() .. " " .. fun() .. " " .. nix_shell() .. " " .. _188_ .. " " .. "%{&filetype != '' ? &filetype : 'text'} " .. " " .. wordcount() .. " " .. "[%P %l:%c]")
  end
  Statusline.inactive = function()
    return "%#Comment# %t%*"
  end
  local group = vim.api.nvim_create_augroup("Statusline", {clear = true})
  local function _193_()
    vim.opt_local.statusline = "%!v:lua.Statusline.active()"
    return nil
  end
  vim.api.nvim_create_autocmd({"WinEnter", "BufEnter"}, {group = group, callback = _193_})
  local function _194_()
    vim.opt_local.statusline = "%!v:lua.Statusline.inactive()"
    return nil
  end
  vim.api.nvim_create_autocmd({"WinLeave", "BufLeave"}, {group = group, callback = _194_})
  local function _195_()
    return vim.cmd.redrawstatus()
  end
  return vim.defer_fn(_195_, 1000)
end
require("fnl.statusline")
package.preload["fnl.tabline"] = package.preload["fnl.tabline"] or function(...)
  local function _196_()
    vim.cmd.redrawtabline()
    return nil
  end
  vim.api.nvim_create_autocmd({"TermRequest", "ModeChanged"}, {desc = "Refresh tabline", callback = _196_})
  Tabline = {}
  local function merge_icon_hl(src, dst)
    local fg = vim.api.nvim_get_hl(0, {name = src, link = false}).fg
    local bg = vim.api.nvim_get_hl(0, {name = dst, link = false}).bg
    local group = (src .. dst)
    if (fg and bg) then
      vim.api.nvim_set_hl(0, group, {fg = fg, bg = bg})
    else
    end
    return group
  end
  local function set_highlights()
    local p = MiniBase16.config.palette
    vim.api.nvim_set_hl(0, "TabActive", {fg = p.base05, bg = p.base02, bold = true})
    vim.api.nvim_set_hl(0, "TabInactive", {fg = p.base00, bg = p.base02})
    vim.api.nvim_set_hl(0, "TabModified", {fg = p.base08, bg = p.base02})
    return vim.api.nvim_set_hl(0, "TabLocked", {fg = p.base09, bg = p.base02})
  end
  set_highlights()
  vim.api.nvim_create_autocmd("ColorScheme", {callback = set_highlights})
  local function listed_bufs()
    local function _198_(b)
      return (vim.api.nvim_buf_is_valid(b) and (1 == vim.fn.buflisted(b)) and (vim.api.nvim_buf_get_name(b) ~= ""))
    end
    return vim.tbl_filter(_198_, vim.api.nvim_list_bufs())
  end
  local function buf_diag(buf)
    local e = #vim.diagnostic.get(buf, {severity = vim.diagnostic.severity.ERROR})
    local w = #vim.diagnostic.get(buf, {severity = vim.diagnostic.severity.WARN})
    local _199_
    if (e > 0) then
      _199_ = ("%#" .. "DiagnosticSignError" .. "# " .. tostring(e) .. "%*")
    else
      _199_ = ""
    end
    local _201_
    if (w > 0) then
      _201_ = ("%#" .. "DiagnosticSignWarn" .. "# " .. tostring(w) .. "%*")
    else
      _201_ = ""
    end
    return (_199_ .. _201_)
  end
  local function workspace_diag()
    local e = #vim.diagnostic.get(nil, {severity = vim.diagnostic.severity.ERROR})
    local w = #vim.diagnostic.get(nil, {severity = vim.diagnostic.severity.WARN})
    local h = #vim.diagnostic.get(nil, {severity = vim.diagnostic.severity.HINT})
    local i = #vim.diagnostic.get(nil, {severity = vim.diagnostic.severity.INFO})
    local _203_
    if (e > 0) then
      _203_ = ("%#" .. "DiagnosticSignError" .. "# " .. tostring(e) .. "%*")
    else
      _203_ = ""
    end
    local _205_
    if (w > 0) then
      _205_ = ("%#" .. "DiagnosticSignWarn" .. "# " .. tostring(w) .. "%*")
    else
      _205_ = ""
    end
    local _207_
    if (h > 0) then
      _207_ = ("%#" .. "DiagnosticSignHint" .. "# " .. tostring(h) .. "%*")
    else
      _207_ = ""
    end
    local _209_
    if (i > 0) then
      _209_ = ("%#" .. "DiagnosticSignInfo" .. "# " .. tostring(i) .. "%*")
    else
      _209_ = ""
    end
    return (_203_ .. _205_ .. _207_ .. _209_)
  end
  Tabline["goto"] = function(n)
    local buf = listed_bufs()[n]
    if buf then
      return vim.api.nvim_set_current_buf(buf)
    else
      return nil
    end
  end
  Tabline.render = function()
    local current = vim.api.nvim_get_current_buf()
    local bufs = listed_bufs()
    local result = ""
    for i, buf in ipairs(bufs) do
      local name = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":t")
      local icon, icon_hl = MiniIcons.get("file", name)
      local modified = (1 == vim.fn.getbufvar(buf, "&modified"))
      local readonly = (1 == vim.fn.getbufvar(buf, "&readonly"))
      local nowrite = not (1 == vim.fn.getbufvar(buf, "&modifiable"))
      local locked = (readonly or nowrite)
      local active = (buf == current)
      local hl
      if locked then
        hl = "TabLocked"
      elseif active then
        hl = "TabActive"
      elseif modified then
        hl = "TabModified"
      else
        hl = "TabInactive"
      end
      local icon_group = merge_icon_hl(icon_hl, hl)
      local status
      local _213_
      if locked then
        _213_ = " \243\176\140\190"
      else
        _213_ = ""
      end
      local _215_
      if modified then
        _215_ = " \226\151\143"
      else
        _215_ = ""
      end
      status = (_213_ .. _215_)
      local _217_
      if (i <= 9) then
        _217_ = (i .. ":")
      else
        _217_ = ""
      end
      result = (result .. "%#" .. hl .. "# " .. _217_ .. " " .. "%#" .. icon_group .. "#" .. icon .. "%*%#" .. hl .. "# " .. (name:gsub("%%", "%%%%")) .. status .. " " .. buf_diag(buf) .. " %*")
    end
    return (result .. "%=%#TabLineFill# " .. workspace_diag() .. " ")
  end
  vim.o.tabline = "%!v:lua.Tabline.render()"
  vim.o.showtabline = 2
  for i = 1, 9 do
    local function _219_()
      return Tabline["goto"](i)
    end
    vim.keymap.set("n", ("<leader>" .. i), _219_, {desc = ("Go to buffer " .. i)})
  end
  local hidden = (vim.g.started_by_firenvim == true)
  local function tabline_update()
    local bufs = listed_bufs()
    if (not hidden and (#bufs > 1)) then
      vim.o.showtabline = 2
    else
      vim.o.showtabline = 0
    end
    return nil
  end
  local function _221_()
    return tabline_update()
  end
  vim.api.nvim_create_autocmd({"BufAdd", "BufDelete", "BufEnter"}, {callback = _221_})
  local function _222_()
    hidden = not hidden
    return tabline_update()
  end
  Tabline.toggle = _222_
  return vim.keymap.set("n", "<leader>tt", Tabline.toggle, {desc = "Toggle tabline"})
end
require("fnl.tabline")
package.preload["fnl.lsp"] = package.preload["fnl.lsp"] or function(...)
  local null_ls = require("null-ls")
  local problems = {{pattern = "\226\128\139", name = "ZERO WIDTH SPACE", replacement = ""}, {pattern = "\194\160", name = "NON-BREAKING SPACE", replacement = " "}, {pattern = "\239\187\191", name = "BYTE ORDER MARK", replacement = ""}, {pattern = "\226\128\141", name = "ZERO WIDTH JOINER", replacement = ""}, {pattern = "\226\128\142", name = "RIGHT-TO-LEFT MARK", replacement = ""}, {pattern = "\226\128\143", name = "LEFT-TO-RIGHT MARK", replacement = ""}}
  local no_problems
  local function _223_(params)
    local diagnostics = {}
    for i, line in ipairs(params.content) do
      for _, problem in ipairs(problems) do
        local col, end_col = line:find(problem.pattern, 1, true)
        if (col and end_col) then
          table.insert(diagnostics, {row = i, col = col, end_col = (end_col + 1), source = "no-problems", message = problem.name, severity = vim.diagnostic.severity.WARN})
        else
        end
      end
    end
    return diagnostics
  end
  no_problems = {method = null_ls.methods.DIAGNOSTICS, filetypes = {}, generator = {fn = _223_}}
  local function when_installed(source)
    local command = source._opts.command
    if (type(command) == "string") then
      local function _225_()
        return (1 == vim.fn.executable(command))
      end
      return source.with({condition = _225_})
    else
      return source
    end
  end
  local function when_folder_exists(source)
    if source._opts.to_temp_file then
      local function _227_(_241)
        return (2 == vim.fn.filewritable(vim.fs.dirname(_241.bufname)))
      end
      return source.with({runtime_condition = _227_})
    else
      return source
    end
  end
  local sources = {null_ls.builtins.formatting.fnlfmt, null_ls.builtins.formatting.stylua, null_ls.builtins.formatting.gofmt, null_ls.builtins.formatting.black, null_ls.builtins.formatting.isort, null_ls.builtins.formatting.nixfmt, null_ls.builtins.formatting.clang_format, null_ls.builtins.formatting.typstyle, null_ls.builtins.formatting.just, null_ls.builtins.formatting.gdformat, null_ls.builtins.formatting.dart_format, null_ls.builtins.formatting.prettierd, null_ls.builtins.formatting.cmake_format, null_ls.builtins.diagnostics.gdlint, null_ls.builtins.diagnostics.glslc.with({extra_args = {"--target-env=opengl"}}), null_ls.builtins.diagnostics.qmllint, null_ls.builtins.diagnostics.vale, null_ls.builtins.diagnostics.markdownlint, null_ls.builtins.diagnostics.checkmake, null_ls.builtins.diagnostics.cmake_lint, null_ls.builtins.diagnostics.statix, null_ls.builtins.diagnostics.deadnix, null_ls.builtins.diagnostics.fish, null_ls.builtins.hover.printenv, null_ls.builtins.completion.spell, null_ls.builtins.code_actions.statix}
  local _229_
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, source in ipairs(sources) do
      local val_28_ = when_folder_exists(when_installed(source))
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    _229_ = tbl_26_
  end
  null_ls.setup({sources = _229_})
  null_ls.register(no_problems)
  local function lsp_format_with_fallback(_opts)
    local opts = (_opts or {})
    local bufnr = (opts.bufnr or 0)
    local get_available = require("null-ls.sources").get_available
    local formatters = get_available(vim.bo[bufnr].filetype, null_ls.methods.FORMATTING)
    local null_ls_formats_3f = (nil ~= formatters[1])
    local filter
    local function _231_(_241)
      return (not null_ls_formats_3f or (_241.name == "null-ls"))
    end
    filter = _231_
    local clients = vim.lsp.get_clients({bufnr = bufnr, method = "textDocument/formatting"})
    if vim.iter(clients):any(filter) then
      return vim.lsp.buf.format({bufnr = bufnr, async = (opts.async or false), timeout_ms = (opts.timeout_ms or 1000), filter = filter})
    else
      return nil
    end
  end
  local function _233_(args)
    if not vim.b[args.buf].autosaving then
      return lsp_format_with_fallback({timeout_ms = 500})
    else
      return nil
    end
  end
  vim.api.nvim_create_autocmd("BufWritePre", {pattern = "*", callback = _233_})
  local function _235_()
    return lsp_format_with_fallback()
  end
  vim.keymap.set({"n", "v"}, "<leader>cf", _235_)
  vim.lsp.inlay_hint.enable()
  local noice = require("noice.lsp")
  local snacks = require("snacks")
  local function n(k, f, d)
    if d then
      return vim.keymap.set("n", k, f, {desc = ("LSP: " .. d)})
    else
      return vim.keymap.set("n", k, f)
    end
  end
  local function _237_()
    return snacks.picker.lsp_references()
  end
  n("grr", _237_, "[G]oto [R]eferences")
  local function _238_()
    return snacks.picker.lsp_implementations()
  end
  n("gI", _238_, "[G]oto [I]mplementation")
  local function _239_()
    return snacks.picker.lsp_workspace_symbols()
  end
  n("<leader>ws", _239_, "[W]orkspace [S]ymbols")
  local function _240_()
    return vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled())
  end
  n("<leader>ei", _240_, "Toggle Inlay")
  local khover = require("khover")
  khover.setup({hover = noice.hover})
  n("K", khover.hover, "Hover Documentation")
  n("<leader>ltd", vim.lsp.buf.type_definition, "Type [D]efinition")
  n("<space>cl", vim.lsp.codelens.run, "[C]ode [L]ens")
  n("<F2>", vim.lsp.buf.rename, "[R]e[n]ame")
  n("<leader>ca", vim.lsp.buf.code_action, "[C]ode [A]ction")
  n("gd", vim.lsp.buf.definition, "[G]oto [D]efinition")
  n("gD", vim.lsp.buf.declaration, "[G]oto [D]eclaration")
  for _, k in ipairs({"agda_ls", "asm_lsp", "ast_grep", "bashls", "cir_lsp_server", "clojure_lsp", "fennel_ls", "janet_lsp", "glsl_analyzer", "neocmake", "nixd", "html", "cssls", "fish_lsp", "just", "omnisharp", "tinymist", "ocamllsp", "nushell", "denols", "jsonls", "pyrefly", "racket_langserver", "wasm_language_tools", "wgsl_analyzer", "zls", "matlab_ls", "gopls"}) do
    vim.lsp.enable(k)
  end
  vim.lsp.config("matlab_ls", {settings = {MATLAB = {indexWorkspace = true, installPath = vim.fn.expand("~/apps/matlab/installation/"), matlabConnectionTiming = "onStart", telemetry = false}}})
  vim.lsp.config("nixd", {settings = {nixd = {nixpkgs = {expr = (vim.g.nix_nixd_nixpkgs or "import <nixpkgs> {}")}, options = {nixos = {expr = vim.g.nix_nixd_nixos_options}, ["home-manager"] = {expr = vim.g.nix_nixd_home_manager_options}}, formatting = {command = {"nixfmt"}}, diagnostic = {suppress = {"sema-escaping-with"}}}}})
  vim.lsp.config("zls", {settings = {zls = {enable_build_on_save = true, inlay_hints_hide_redundant_param_names = true, inlay_hints_hide_redundant_param_names_last_token = true, warn_style = true, highlight_global_var_declarations = true, build_on_save_args = {"-fincremental", "-j4"}}}})
  vim.lsp.config("racket_langserver", {cmd = {"racket-langserver"}})
  vim.filetype.add({extension = {scrbl = "racket"}})
  vim.g.no_racket_maps = true
  local function hide_lsp_overlays()
    vim.api.nvim_set_hl(0, "@lsp.type.comment.zig", {})
    vim.api.nvim_set_hl(0, "@lsp.type.string.zig", {})
    return vim.api.nvim_set_hl(0, "@lsp.type.string.rust", {})
  end
  hide_lsp_overlays()
  return vim.api.nvim_create_autocmd("ColorScheme", {callback = hide_lsp_overlays})
end
require("fnl.lsp")
package.preload["fnl.dap"] = package.preload["fnl.dap"] or function(...)
  local function setup()
    local dap = require("dap")
    require("nvim-dap-virtual-text").setup()
    local frontend = require("dap-view")
    frontend.setup({winbar = {controls = {enabled = true}}})
    dap.listeners.before.attach.dapui_config = function()
      return frontend.open()
    end
    dap.listeners.before.launch.dapui_config = function()
      return frontend.open()
    end
    dap.listeners.before.event_terminated.dapui_config = function()
      return frontend.close()
    end
    dap.listeners.before.event_exited.dapui_config = function()
      return frontend.close()
    end
    do
      local firefox_debug = os.getenv("VSCODE_FIREFOX_DEBUG")
      if firefox_debug then
        dap.adapters.firefox = {type = "executable", command = "node", args = {(firefox_debug .. "/dist/adapter.bundle.js")}}
      else
      end
    end
    dap.configurations.typescript = {{name = "Debug Firefox", type = "firefox", request = "launch", reAttach = true, url = "http://localhost:8080", webRoot = "${workspaceFolder}", firefoxExecutable = (os.getenv("BROWSER") or "firefox")}, {name = "Attach Firefox", type = "firefox", request = "attach", reAttach = true, url = "http://localhost:8080", webRoot = "${workspaceFolder}", firefoxExecutable = (os.getenv("BROWSER") or "firefox")}}
    dap.configurations.javascript = dap.configurations.typescript
    dap.configurations.javascriptreact = dap.configurations.typescript
    dap.configurations.typescriptreact = dap.configurations.typescript
    dap.adapters.gdb = {type = "executable", command = "gdb", args = {"--interpreter=dap", "--eval-command", "set print pretty on"}}
    dap.adapters["rust-gdb"] = {type = "executable", command = "rust-gdb", args = {"--interpreter=dap", "--eval-command", "set print pretty on"}}
    do
      local pick_2_auto
      local function _242_()
        return vim.fn.input("Path to executable: ", (vim.fn.getcwd() .. "/"), "file")
      end
      pick_2_auto = _242_
      local function _243_()
        local name_3_auto = vim.fn.input("Executable name (filter): ")
        return require("dap.utils").pick_process({filter = name_3_auto})
      end
      dap.configurations.c = {{args = {}, cwd = "${workspaceFolder}", name = "Launch", program = pick_2_auto, request = "launch", stopAtBeginningOfMainSubprogram = false, type = "gdb"}, {cwd = "${workspaceFolder}", name = "Select and attach to process", pid = _243_, program = pick_2_auto, request = "attach", type = "gdb"}, {cwd = "${workspaceFolder}", name = "Attach to gdbserver :1234", program = pick_2_auto, request = "attach", target = "localhost:1234", type = "gdb"}}
    end
    dap.configurations.cpp = dap.configurations.c
    dap.configurations.zig = dap.configurations.c
    do
      local pick_2_auto
      local function _244_()
        return vim.fn.input("Path to executable: ", (vim.fn.getcwd() .. "/"), "file")
      end
      pick_2_auto = _244_
      local function _245_()
        local name_3_auto = vim.fn.input("Executable name (filter): ")
        return require("dap.utils").pick_process({filter = name_3_auto})
      end
      dap.configurations.rust = {{args = {}, cwd = "${workspaceFolder}", name = "Launch", program = pick_2_auto, request = "launch", stopAtBeginningOfMainSubprogram = false, type = "rust-gdb"}, {cwd = "${workspaceFolder}", name = "Select and attach to process", pid = _245_, program = pick_2_auto, request = "attach", type = "rust-gdb"}, {cwd = "${workspaceFolder}", name = "Attach to gdbserver :1234", program = pick_2_auto, request = "attach", target = "localhost:1234", type = "rust-gdb"}}
    end
    local keymap_restore = {}
    local sessions = 0
    dap.listeners.after.event_initialized.me = function()
      sessions = (sessions + 1)
      if (sessions == 1) then
        keymap_restore = {}
        for _, keymap in ipairs(vim.api.nvim_get_keymap("n")) do
          if (keymap.lhs == "K") then
            table.insert(keymap_restore, keymap)
          else
          end
        end
        for _, buf in ipairs(vim.api.nvim_list_bufs()) do
          for _0, keymap in ipairs(vim.api.nvim_buf_get_keymap(buf, "n")) do
            if (keymap.lhs == "K") then
              table.insert(keymap_restore, keymap)
              vim.api.nvim_buf_del_keymap(buf, "n", "K")
            else
            end
          end
        end
        local function _248_()
          return frontend.hover()
        end
        return vim.keymap.set("n", "K", _248_, {silent = true})
      else
        return nil
      end
    end
    dap.listeners.after.event_terminated.me = function()
      if (sessions > 0) then
        sessions = (sessions - 1)
        if (sessions == 0) then
          vim.keymap.del("n", "K")
          for _, keymap in ipairs(keymap_restore) do
            if (keymap.buffer == 0) then
              vim.fn.mapset(keymap)
            else
              if vim.api.nvim_buf_is_valid(keymap.buffer) then
                local function _250_()
                  return vim.fn.mapset(keymap)
                end
                vim.api.nvim_buf_call(keymap.buffer, _250_)
              else
              end
            end
          end
          keymap_restore = {}
          return nil
        else
          return nil
        end
      else
        return nil
      end
    end
    vim.keymap.set("n", "<leader>db", dap.toggle_breakpoint, {desc = "Dap toggle_breakpoint"})
    vim.keymap.set("n", "<leader>dc", dap.continue, {desc = "Dap continue"})
    vim.keymap.set("n", "<leader>do", dap.step_over, {desc = "Dap step_over"})
    vim.keymap.set("n", "<leader>di", dap.step_into, {desc = "Dap step_into"})
    vim.keymap.set("n", "<leader>dt", dap.terminate, {desc = "Dap terminate"})
    vim.keymap.set("n", "<leader>dr", dap.repl.open, {desc = "Dap repl.open"})
    vim.keymap.set("n", "<M-c>", dap.continue, {desc = "Dap continue."})
    vim.keymap.set("n", "<M-o>", dap.step_over, {desc = "Dap step_over."})
    vim.keymap.set("n", "<M-i>", dap.step_into, {desc = "Dap step_into."})
    vim.keymap.set("n", "<M-t>", dap.terminate, {desc = "Dap terminate."})
    vim.keymap.set("n", "<M-r>", dap.repl.open, {desc = "Dap repl.open."})
    vim.keymap.set("n", "<leader>dui", frontend.open, {desc = "Dap ui open"})
    vim.keymap.set("n", "<leader>dux", frontend.close, {desc = "Dap ui close"})
    vim.keymap.set("n", "<leader>det", require("nvim-dap-virtual-text").toggle, {desc = "Dap virt text toggle"})
    for name, sign in pairs({DapBreakpoint = {text = "\239\134\146", texthl = "DiagnosticError", linehl = "", numhl = ""}, DapBreakpointCondition = {text = "\239\129\153", texthl = "DiagnosticWarn", linehl = "", numhl = ""}, DapBreakpointRejected = {text = "\239\129\170", texthl = "DiagnosticError", linehl = "", numhl = ""}, DapLogPoint = {text = "\243\176\134\136", texthl = "DiagnosticInfo", linehl = "", numhl = ""}, DapStopped = {text = "\239\129\161", texthl = "DiagnosticWarn", linehl = "CursorLine", numhl = "DiagnosticWarn"}}) do
      vim.fn.sign_define(name, sign)
    end
    return vim.api.nvim_exec_autocmds("User", {pattern = "DapSetup"})
  end
  local function _255_()
    for _, p in ipairs({"nvim-dap-view", "nvim-dap-virtual-text"}) do
      vim.cmd.packadd(p)
    end
    return nil
  end
  return require("lz.n").load({"nvim-dap", keys = {"<leader>db", "<leader>dc", "<leader>do", "<leader>di", "<leader>dt", "<leader>dr", "<M-c>", "<M-o>", "<M-i>", "<M-t>", "<M-r>", "<leader>dui", "<leader>dux", "<leader>det"}, cmd = {"DapContinue", "DapNew", "DapToggleBreakpoint"}, before = _255_, after = setup})
end
require("fnl.dap")
package.preload["fnl.mcu"] = package.preload["fnl.mcu"] or function(...)
  Mcu = {}
  local defaults = {server = "pyocd gdbserver", ready = "listening on port", port = 3333, gdb = "gdb", reset = {"monitor reset halt"}, run_to = "main", rtt = {port = 19021, channel = 0}, filetypes = {"c", "cpp", "asm", "zig"}}
  local config = nil
  local server = nil
  local log = nil
  local function notify(msg, level)
    return vim.notify(("mcu: " .. msg), level)
  end
  local function elf()
    local function _256_()
      if (type(config.elf) == "function") then
        return config.elf()
      else
        return config.elf
      end
    end
    return vim.fs.joinpath(config.root, _256_())
  end
  local function server_output(_, data)
    vim.api.nvim_buf_set_lines(log, -1, -1, false, data)
    if (server and not server.ready) then
      server.tail = (server.tail .. table.concat(data, "\n"))
      if string.find(server.tail, config.ready, 1, true) then
        server.ready = true
        for _0, f in ipairs(server.waiting) do
          f()
        end
      else
      end
      server.tail = (server.tail:match("[^\n]*$") or "")
      return nil
    else
      return nil
    end
  end
  local function server_exit(_, code)
    if (server and not server.stopping and (code ~= 0)) then
      notify(("gdb server exited with " .. code .. ", see :McuServer"), vim.log.levels.ERROR)
    else
    end
    server = nil
    return nil
  end
  local function server_start(on_ready)
    if not (log and vim.api.nvim_buf_is_valid(log)) then
      log = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_name(log, "mcu://gdbserver")
    else
    end
    if not server then
      server = {tail = "", waiting = {on_ready}, ready = false}
      server.job = vim.fn.jobstart(config.server, {cwd = config.root, on_stdout = server_output, on_stderr = server_output, on_exit = server_exit})
      return nil
    elseif server.ready then
      return on_ready()
    else
      return table.insert(server.waiting, on_ready)
    end
  end
  local function server_toggle(opts)
    if (server and opts.bang) then
      server.stopping = true
      return vim.fn.jobstop(server.job)
    else
      local function _262_()
        return notify("gdb server up")
      end
      server_start(_262_)
      return vim.cmd(("botright sbuffer " .. log))
    end
  end
  local function repl(session, cmd)
    local err, res = session:request("evaluate", {expression = cmd, context = "repl"})
    local dap_repl = require("dap.repl")
    dap_repl.append(("> " .. cmd))
    if err then
      dap_repl.append(err.message)
      return nil
    else
      if (res.result ~= "") then
        dap_repl.append(vim.trim(res.result))
      else
      end
      return res.result
    end
  end
  local function on_attach(session)
    if session.config.mcu_load then
      if repl(session, "load") then
        for _, cmd in ipairs(config.reset) do
          repl(session, cmd)
        end
        repl(session, "maintenance flush register-cache")
        if config.run_to then
          repl(session, ("tbreak " .. config.run_to))
          return session:request("continue", {threadId = 1})
        else
          return nil
        end
      else
        return nil
      end
    else
      return nil
    end
  end
  local function mcu_session_3f(session)
    return (session and (session.config.type == "mcu"))
  end
  local function configurations()
    return {{name = "Flash and debug", type = "mcu", request = "attach", target = ("localhost:" .. config.port), program = elf, mcu_load = true}, {name = "Attach to the running board", type = "mcu", request = "attach", target = ("localhost:" .. config.port), program = elf, mcu_load = false}}
  end
  local periph = {buf = nil, list = nil, open = {}, text = {}}
  local function monitor(session, cmd)
    local err, res = session:request("evaluate", {expression = ("monitor " .. cmd), context = "repl"})
    if err then
      return ("error: " .. err.message)
    else
      return res.result
    end
  end
  local function periph_lines()
    local lines = {}
    local rows = {}
    local function add(text, row)
      table.insert(lines, text)
      return table.insert(rows, row)
    end
    local function sign(key)
      if periph.open[key] then
        return "- "
      else
        return "+ "
      end
    end
    add((sign("fault") .. "Faults"), {key = "fault"})
    if periph.open.fault then
      for _, l in ipairs(vim.split((periph.text.fault or ""), "\n", {trimempty = true})) do
        add(("  " .. l), {})
      end
    else
    end
    for _, p in ipairs((periph.list or {})) do
      add((sign(p.name) .. p.name), {key = p.name})
      if periph.open[p.name] then
        for _0, l in ipairs(vim.split((periph.text[p.name] or ""), "\n", {trimempty = true})) do
          local reg = l:match("^%S+%.(%S+) @")
          local key = (reg and (p.name .. "." .. reg))
          local function _272_()
            if key then
              return {key = key}
            else
              return {}
            end
          end
          add(("    " .. l), _272_())
          if (key and periph.open[key]) then
            for _1, f in ipairs(vim.split((periph.text[key] or ""), "\n", {trimempty = true})) do
              if f:match("^%s") then
                add(("      " .. vim.trim(f)), {})
              else
              end
            end
          else
          end
        end
      else
      end
    end
    return lines, rows
  end
  local function periph_render()
    if (periph.buf and vim.api.nvim_buf_is_valid(periph.buf)) then
      local lines, rows = periph_lines()
      periph.rows = rows
      vim.bo[periph.buf]["modifiable"] = true
      vim.api.nvim_buf_set_lines(periph.buf, 0, -1, false, lines)
      vim.bo[periph.buf]["modifiable"] = false
      return nil
    else
      return nil
    end
  end
  local function periph_read(session, key)
    local function _277_()
      if (key == "fault") then
        return "show fault"
      elseif key:find(".", 1, true) then
        return ("rr -p -f " .. key)
      else
        return ("rr -p " .. key)
      end
    end
    periph.text[key] = monitor(session, _277_())
    return nil
  end
  local function periph_list(session)
    local out = monitor(session, "show peripherals")
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for line in out:gmatch("[^\n]+") do
        local val_28_
        do
          local name = line:match("^%s*0x%x+:%s+(%S+)")
          if name then
            val_28_ = {name = name}
          else
            val_28_ = nil
          end
        end
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      periph.list = tbl_26_
    end
    return nil
  end
  local function periph_refresh()
    local session = require("dap").session()
    if (mcu_session_3f(session) and session.stopped_thread_id) then
      local function _280_()
        if not periph.list then
          periph_list(session)
        else
        end
        for key, _ in pairs(periph.open) do
          periph_read(session, key)
        end
        return periph_render()
      end
      return coroutine.wrap(_280_)()
    else
      return nil
    end
  end
  local function periph_toggle()
    local row = periph.rows[vim.fn.line(".")]
    local key = (row and row.key)
    if key then
      local _283_
      if periph.open[key] then
        _283_ = nil
      else
        _283_ = true
      end
      periph.open[key] = _283_
      if periph.open[key] then
        return periph_refresh()
      else
        return periph_render()
      end
    else
      return nil
    end
  end
  local function periph_buffer()
    local buf = vim.api.nvim_create_buf(false, true)
    periph.buf = buf
    vim.api.nvim_buf_set_name(buf, "mcu://peripherals")
    vim.bo[buf]["filetype"] = "mcu-peripherals"
    vim.keymap.set("n", "<CR>", periph_toggle, {buffer = buf, desc = "Open or close"})
    vim.keymap.set("n", "r", periph_refresh, {buffer = buf, desc = "Read again"})
    periph_render()
    return buf
  end
  local rtt = {buf = nil, chan = nil, tcp = nil, up = false}
  local function rtt_write(text)
    if rtt.chan then
      return vim.api.nvim_chan_send(rtt.chan, (text:gsub("\r?\n", "\r\n")))
    else
      return nil
    end
  end
  local function rtt_connect()
    local tcp = vim.uv.new_tcp()
    rtt.tcp = tcp
    local function _288_(err)
      if err then
        local function _289_()
          return rtt_write(("rtt: " .. err .. "\n"))
        end
        return vim.schedule(_289_)
      else
        local function _290_(_, data)
          if data then
            local function _291_()
              return rtt_write(data)
            end
            return vim.schedule(_291_)
          else
            return nil
          end
        end
        return tcp:read_start(_290_)
      end
    end
    return tcp:connect("127.0.0.1", config.rtt.port, _288_)
  end
  local function rtt_start(session)
    rtt.up = "trying"
    local err, addr = session:request("evaluate", {expression = "(unsigned long)&_SEGGER_RTT", context = "watch"})
    local _, size
    if addr then
      _, size = session:request("evaluate", {expression = "sizeof(_SEGGER_RTT)", context = "watch"})
    else
      _, size = nil
    end
    if (err and err.message:find("No symbol", 1, true)) then
      rtt_write("no _SEGGER_RTT in the elf\n")
      rtt.up = "none"
      return nil
    elseif not size then
      rtt.up = false
      return nil
    else
      local out = (monitor(session, string.format("rtt setup %s %s SEGGER RTT", addr.result, size.result)) .. monitor(session, "rtt start"))
      local found = out:find("Found RTT control block", 1, true)
      if found then
        monitor(session, string.format("rtt server start %d %d", config.rtt.port, config.rtt.channel))
        rtt_connect()
      else
      end
      if found then
        rtt.up = true
      else
        rtt.up = false
      end
      return nil
    end
  end
  local function rtt_close()
    if rtt.tcp then
      rtt.tcp:close()
      rtt.tcp = nil
    else
    end
    rtt.up = false
    return nil
  end
  local function rtt_buffer()
    local buf = vim.api.nvim_create_buf(false, true)
    rtt.buf = buf
    local function _299_(_, _0, _1, data)
      if rtt.tcp then
        return rtt.tcp:write(data)
      else
        return nil
      end
    end
    rtt.chan = vim.api.nvim_open_term(buf, {on_input = _299_})
    return buf
  end
  local function on_stopped(session)
    periph_refresh()
    if (rtt.buf and not rtt.up) then
      local function _301_()
        return rtt_start(session)
      end
      return coroutine.wrap(_301_)()
    else
      return nil
    end
  end
  local function dap_setup()
    local dap = require("dap")
    local view = require("dap-view")
    local sections = require("dap-view.setup").config.winbar.sections
    dap.adapters.mcu = function(callback, cfg)
      local adapter = {type = "executable", command = config.gdb, args = {"--interpreter=dap", "--eval-command", "set print pretty on"}}
      local start
      local function _303_()
        local function _304_()
          return callback(adapter)
        end
        return server_start(_304_)
      end
      start = _303_
      if cfg.mcu_load then
        return Utils.build(start, config.build)
      else
        return start()
      end
    end
    for _, ft in ipairs(config.filetypes) do
      dap.configurations[ft] = configurations()
    end
    view.register_view("peripherals", {label = "Peripherals", keymap = "P", buffer = periph_buffer, action = periph_refresh})
    local function _306_()
      local session = dap.session()
      if mcu_session_3f(session) then
        return on_stopped(session)
      else
        return nil
      end
    end
    view.register_view("rtt", {label = "RTT", keymap = "O", buffer = rtt_buffer, action = _306_})
    if not vim.tbl_contains(sections, "peripherals") then
      view.setup({winbar = {sections = vim.list_extend(vim.deepcopy(sections), {"peripherals", "rtt"})}})
    else
    end
    dap.listeners.after.event_stopped.mcu = function(session, body)
      if mcu_session_3f(session) then
        if (body.reason == "attach") then
          local function _309_()
            return on_attach(session)
          end
          return coroutine.wrap(_309_)()
        else
          return on_stopped(session)
        end
      else
        return nil
      end
    end
    dap.listeners.after.event_terminated.mcu = function(session)
      if mcu_session_3f(session) then
        rtt_close()
        periph.list = nil
        return nil
      else
        return nil
      end
    end
    return dap.listeners.after.event_terminated.mcu
  end
  local function debug(n)
    require("lz.n").trigger_load("nvim-dap")
    return require("dap").run(configurations()[n])
  end
  local function menu()
    local entries
    local function _313_()
      return Utils.build(nil, config.build)
    end
    local function _314_()
      return debug(1)
    end
    local function _315_()
      return debug(2)
    end
    entries = vim.list_extend(vim.deepcopy((config.actions or {})), {{"Build", _313_}, {"Flash", Utils.run}, {"Flash and debug", _314_}, {"Attach to the running board", _315_}})
    if config.serial then
      local function _316_()
        return Utils.open_tmp_term(config.serial)
      end
      table.insert(entries, {"Serial console", _316_})
    else
    end
    local function _318_()
      return server_toggle({bang = false})
    end
    table.insert(entries, {"Gdb server log", _318_})
    if server then
      local function _319_()
        return server_toggle({bang = true})
      end
      table.insert(entries, {"Stop the gdb server", _319_})
    else
    end
    local function _321_(_241)
      return _241[1]
    end
    local function _322_(_241)
      if _241 then
        return _241[2]()
      else
        return nil
      end
    end
    return vim.ui.select(entries, {prompt = ("mcu " .. vim.fs.relpath(config.root, elf())), format_item = _321_}, _322_)
  end
  Mcu.menu = menu
  Mcu.setup = function(opts)
    config = vim.tbl_extend("force", defaults, {root = vim.fn.getcwd()}, opts)
    vim.g.build_cmd = config.build
    vim.g.run_cmd = config.flash
    vim.g.build_dir = config.root
    vim.api.nvim_create_autocmd("User", {group = vim.api.nvim_create_augroup("mcu", {clear = true}), pattern = "DapSetup", callback = dap_setup})
    if package.loaded.dap then
      dap_setup()
    else
    end
    vim.api.nvim_create_user_command("McuServer", server_toggle, {bang = true, desc = "Start the gdb server and show its log, ! stops it"})
    if config.serial then
      local function _325_()
        return Utils.open_tmp_term(config.serial)
      end
      vim.api.nvim_create_user_command("McuSerial", _325_, {desc = "Serial console in a terminal"})
      vim.keymap.set("n", "<leader>mu", ":McuSerial<CR>", {desc = "Mcu serial"})
    else
    end
    vim.keymap.set("n", "<leader>mm", menu, {desc = "Mcu actions"})
    local function _327_()
      return debug(1)
    end
    return vim.keymap.set("n", "<leader>dm", _327_, {desc = "Dap mcu flash and debug"})
  end
  return Mcu.setup
end
require("fnl.mcu")
package.preload["fnl.pdf"] = package.preload["fnl.pdf"] or function(...)
  Pdf = {}
  local idle_ms = 10000
  local states = {}
  local function st(buf)
    local or_328_ = states[buf]
    if not or_328_ then
      local s = {lines = {}, compiled = false, opened = false, typing = false, viewed = false}
      states[buf] = s
      or_328_ = s
    end
    return or_328_
  end
  Pdf["alive?"] = function(job)
    return ((job == true) or (job and (-1 == vim.fn.jobwait({job}, 0)[1])))
  end
  Pdf.spawn = function(cmd, opts)
    local job = vim.fn.jobstart(cmd, opts)
    if (job > 0) then
      return job
    else
      return vim.notify((cmd[1] .. " did not start"), vim.log.levels.ERROR)
    end
  end
  Pdf.pdf_of = function(buf)
    return (vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":p:r") .. ".pdf")
  end
  local function set_status()
    return vim.cmd.redrawstatus({bang = true})
  end
  local function open_viewer(buf, pdf)
    local function _331_()
      if vim.api.nvim_buf_is_valid(buf) then
        vim.b[buf]["pdf_viewer"] = nil
        return set_status()
      else
        return nil
      end
    end
    vim.b[buf]["pdf_viewer"] = Pdf.spawn({"zathura", pdf}, {on_exit = _331_})
    return set_status()
  end
  local function show(buf)
    local s = st(buf)
    local efm = vim.bo[buf].errorformat
    local title = (s.backend.name .. " " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":~:."))
    if (s.compiled and not s.typing) then
      do
        local items = vim.fn.getqflist({lines = s.lines, efm = efm}).items
        local errors
        do
          local n = 0
          for _, e in ipairs(items) do
            if (e.type == "e") then
              n = (n + 1)
            else
              n = n
            end
          end
          errors = n
        end
        local mine = (title == vim.fn.getqflist({title = 0}).title)
        vim.b[buf]["pdf_errors"] = errors
        if (mine or (#items > 0)) then
          Utils.set_qf(title, s.lines, efm)
        else
        end
        if ((errors > 0) and not s.opened) then
          s.opened = true
          vim.cmd("botright copen")
          vim.cmd("wincmd p")
        elseif (mine and (0 == #items)) then
          vim.cmd.cclose()
        else
        end
        if ((0 == errors) and not s.viewed and (1 == vim.fn.filereadable(Pdf.pdf_of(buf)))) then
          s.viewed = true
          open_viewer(buf, Pdf.pdf_of(buf))
        else
        end
      end
      return set_status()
    else
      return nil
    end
  end
  Pdf.compiling = function(buf)
    local s = st(buf)
    s.lines = {}
    s.compiled = false
    s.opened = false
    return nil
  end
  Pdf.compiled = function(buf, lines)
    local s = states[buf]
    if (s and vim.api.nvim_buf_is_loaded(buf)) then
      s.lines = lines
      s.compiled = true
      return show(buf)
    else
      return nil
    end
  end
  local function release(buf)
    local s = st(buf)
    if s.timer then
      s.timer:stop()
    else
    end
    s.typing = false
    return show(buf)
  end
  local function hold(buf)
    local s = st(buf)
    s.typing = true
    if not s.timer then
      s.timer = vim.uv.new_timer()
    else
    end
    s.timer:stop()
    local function _341_()
      return release(buf)
    end
    return s.timer:start(idle_ms, 0, vim.schedule_wrap(_341_))
  end
  local function autosave(buf)
    if (vim.b[buf].pdf_auto and Pdf["alive?"](vim.b[buf].pdf_build) and vim.bo[buf].modified and ("" == vim.bo[buf].buftype) and ("" ~= vim.api.nvim_buf_get_name(buf))) then
      hold(buf)
      vim.b[buf]["autosaving"] = true
      vim.cmd("silent! update")
      vim.b[buf]["autosaving"] = nil
      local s = st(buf)
      if s.backend.write then
        return s.backend.write(buf)
      else
        return nil
      end
    else
      return nil
    end
  end
  local function start(buf)
    local s = st(buf)
    s.viewed = false
    s.typing = false
    vim.cmd("silent! wall")
    vim.b[buf]["pdf_errors"] = 0
    local function _344_()
      if vim.api.nvim_buf_is_valid(buf) then
        vim.b[buf]["pdf_build"] = nil
        return set_status()
      else
        return nil
      end
    end
    vim.b[buf]["pdf_build"] = s.backend.start(buf, _344_)
    return set_status()
  end
  local function stop(buf)
    do
      local build = vim.b[buf].pdf_build
      if (build == true) then
        vim.b[buf]["pdf_build"] = nil
      elseif build then
        vim.fn.jobstop(build)
      else
      end
    end
    do
      local viewer = vim.b[buf].pdf_viewer
      if viewer then
        vim.fn.jobstop(viewer)
      else
      end
    end
    return set_status()
  end
  local function toggle()
    local buf = vim.api.nvim_get_current_buf()
    local build = Pdf["alive?"](vim.b.pdf_build)
    local viewer = Pdf["alive?"](vim.b.pdf_viewer)
    if (build and viewer) then
      return stop(buf)
    elseif build then
      if (1 == vim.fn.filereadable(Pdf.pdf_of(buf))) then
        return open_viewer(buf, Pdf.pdf_of(buf))
      else
        return vim.notify("no pdf yet", vim.log.levels.WARN)
      end
    else
      return start(buf)
    end
  end
  local function toggle_autosave()
    local buf = vim.api.nvim_get_current_buf()
    if vim.b[buf].pdf_auto then
      vim.b[buf]["pdf_auto"] = nil
      release(buf)
    else
      vim.b[buf]["pdf_auto"] = true
    end
    return set_status()
  end
  local function unload(buf)
    local s = states[buf]
    if (s and s.timer) then
      s.timer:stop()
      s.timer:close()
    else
    end
    stop(buf)
    states[buf] = nil
    return nil
  end
  local function written(buf)
    local s = st(buf)
    if (s.backend.write and Pdf["alive?"](vim.b[buf].pdf_build)) then
      s.backend.write(buf)
    else
    end
    if not vim.b[buf].autosaving then
      return release(buf)
    else
      return nil
    end
  end
  local function quiet(f)
    local function _354_(args)
      f(args.buf)
      return nil
    end
    return _354_
  end
  local group = vim.api.nvim_create_augroup("pdf_build", {clear = true})
  Pdf.attach = function(backend)
    if ("" == vim.bo.buftype) then
      local buf = vim.api.nvim_get_current_buf()
      st(buf)["backend"] = backend
      vim.b[buf]["pdf_tool"] = backend.name
      vim.api.nvim_clear_autocmds({group = group, buffer = buf})
      vim.api.nvim_create_autocmd({"BufDelete", "BufWipeout"}, {group = group, buffer = buf, callback = quiet(unload)})
      vim.api.nvim_create_autocmd({"TextChanged", "TextChangedI", "InsertLeave"}, {group = group, buffer = buf, callback = quiet(autosave)})
      vim.api.nvim_create_autocmd("BufWritePost", {group = group, buffer = buf, callback = quiet(written)})
      vim.keymap.set("n", "<leader>mr", toggle, {buffer = buf, desc = (backend.name .. " build and zathura")})
      return vim.keymap.set("n", "<leader>mt", toggle_autosave, {buffer = buf, desc = (backend.name .. " autosave, holds errors while typing")})
    else
      return nil
    end
  end
  return Pdf.attach
end
require("fnl.pdf")
if Fennel then
  local function _356_(opts)
    return vim.print(Fennel.eval(opts.args))
  end
  return vim.api.nvim_create_user_command("Fnl", _356_, {nargs = "+"})
else
  return nil
end
