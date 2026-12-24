local function marker(line)
  local text = vim.trim(line)
  local found = nil
  for _, part in ipairs(vim.split(vim.bo.comments, ",", {plain = true})) do
    local flags, lead = part:match("^([^:]*):(.+)$")
    if (lead and not flags:find("[smef]") and (lead ~= ">") and vim.startswith(text, lead) and (#lead > #(found or ""))) then
      found = lead
    else
      found = found
    end
  end
  return found
end
local function split(line)
  local lead = marker(line)
  if lead then
    local _, stop = line:find(lead, 1, true)
    return line:sub(1, stop), line:sub((stop + 1))
  else
    return nil
  end
end
local function code_3f(text)
  return (nil ~= (text:find("^     ") or text:find("^ ?\t")))
end
local function block_around(row)
  local head = split(vim.fn.getline(row))
  local same_3f
  local function _3_(_241)
    return (((1 <= _241) and (_241 <= vim.fn.line("$"))) and (head == split(vim.fn.getline(_241))))
  end
  same_3f = _3_
  if head then
    local first = row
    local last = row
    while same_3f((first - 1)) do
      first = (first - 1)
    end
    while same_3f((last + 1)) do
      last = (last + 1)
    end
    return first, last
  else
    return nil
  end
end
local function prose_runs(first, last)
  local runs = {}
  local fenced = false
  local open = nil
  for row = first, last do
    local _, text = split(vim.fn.getline(row))
    local fence = text:find("^%s*```")
    if (fenced or fence or code_3f(text) or not text:find("^ +%S")) then
      open = nil
    elseif open then
      open[2] = row
    else
      open = {row, row}
      table.insert(runs, open)
    end
    if fence then
      fenced = not fenced
    else
    end
  end
  return runs
end
local function format(first, last)
  for row = first, last do
    local line = vim.fn.getline(row)
    local bare = line:gsub("%s+$", "")
    if (line ~= bare) then
      vim.fn.setline(row, bare)
    else
    end
  end
  local runs = prose_runs(first, last)
  for i = #runs, 1, -1 do
    local _let_8_ = runs[i]
    local from = _let_8_[1]
    local to = _let_8_[2]
    vim.cmd(string.format("keepjumps normal! %dGgw%dG", from, to))
  end
  return nil
end
local function format_under_cursor()
  local first, last = block_around(vim.fn.line("."))
  if (first and vim.bo.modifiable) then
    local ns = vim.api.nvim_create_namespace("comment_format")
    local _let_9_ = vim.api.nvim_win_get_cursor(0)
    local row = _let_9_[1]
    local col = _let_9_[2]
    local cursor = vim.api.nvim_buf_set_extmark(0, ns, (row - 1), col, {})
    local view = vim.fn.winsaveview()
    local folds = vim.wo.foldenable
    local indentexpr = vim.bo.indentexpr
    vim.wo.foldenable = false
    vim.bo.indentexpr = ""
    format(first, last)
    vim.bo.indentexpr = indentexpr
    vim.wo.foldenable = folds
    do
      local _let_10_ = vim.api.nvim_buf_get_extmark_by_id(0, ns, cursor, {})
      local r = _let_10_[1]
      local c = _let_10_[2]
      vim.fn.winrestview({topline = view.topline, lnum = (r + 1), col = c})
    end
    return vim.api.nvim_buf_clear_namespace(0, ns, 0, -1)
  else
    return nil
  end
end
vim.keymap.set("n", "<leader>cw", format_under_cursor, {desc = "Wrap comment"})
local function wrap_comments()
  local _, text = split(vim.api.nvim_get_current_line())
  local on = (text and not code_3f(text))
  local options = vim.bo.formatoptions
  if (on and not options:find("c")) then
    vim.bo.formatoptions = (options .. "c")
  elseif (not on and options:find("c")) then
    vim.bo.formatoptions = options:gsub("c", "")
  else
  end
  return nil
end
vim.api.nvim_create_autocmd({"InsertEnter", "InsertCharPre"}, {callback = wrap_comments})
local function _13_()
  if (vim.bo.textwidth == vim.go.textwidth) then
    return vim.opt_local.formatoptions:remove("t")
  else
    return nil
  end
end
vim.api.nvim_create_autocmd("InsertEnter", {callback = _13_})
local function _15_()
  vim.bo.textwidth = 72
  return nil
end
vim.api.nvim_create_autocmd("FileType", {pattern = {"mail", "gitsendemail"}, callback = _15_})
local function header_fence(buf, row)
  local top = row
  local line
  local function _16_(_241)
    return vim.api.nvim_buf_get_lines(buf, _241, (_241 + 1), false)[1]
  end
  line = _16_
  while ((0 < top) and vim.startswith(line((top - 1)), "//!")) do
    top = (top - 1)
  end
  local open = nil
  for _, text in ipairs(vim.api.nvim_buf_get_lines(buf, top, row, false)) do
    local lang = text:match("^//!%s*```(.*)$")
    if not lang then
      open = open
    elseif open then
      open = nil
    else
      open = vim.trim(lang)
    end
  end
  return open
end
local function _18_(captures, _, source, pred, metadata)
  local id = pred[2]
  local node = captures[id][1]
  local row, col, _0, _end = node:range()
  local fence = ((type(source) == "number") and header_fence(source, row))
  local _19_
  if (fence and (fence ~= "zig")) then
    _19_ = _end
  else
    _19_ = (col + 3)
  end
  metadata[id] = {range = {row, _19_, (row + 1), 0}}
  return nil
end
return vim.treesitter.query.add_directive("code-line!", _18_, {force = true})
