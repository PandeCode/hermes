vim.g.zig_fmt_parse_errors = 0
vim.g.zig_fmt_autosave = 0
if (vim.g.zig_organise_imports == nil) then
  vim.g.zig_organise_imports = false
else
end
if (vim.g.zig_fix_all == nil) then
  vim.g.zig_fix_all = false
else
end
local function find_ancestor_by(node, ancestor, query)
  if (nil ~= node) then
    local parent = node:parent()
    while ((nil ~= parent) and (query(parent) ~= ancestor)) do
      parent = parent:parent()
    end
    return parent
  else
    return nil
  end
end
local function find_ancestor_by_type(node, ancestor)
  local function _4_(n)
    return n:type()
  end
  return find_ancestor_by(node, ancestor, _4_)
end
local function child_of_type(node, t)
  local found = nil
  for child in node:iter_children() do
    local or_5_ = found
    if not or_5_ then
      if (child:type() == t) then
        or_5_ = child
      else
        or_5_ = nil
      end
    end
    found = or_5_
  end
  return found
end
local function text_of(node)
  return vim.treesitter.get_node_text(node, 0)
end
local function field(node, name)
  return node:field(name)[1]
end
local function current_node()
  local parser = vim.treesitter.get_parser(0, "zig", {error = false})
  if parser then
    parser:parse()
    return vim.treesitter.get_node()
  else
    return nil
  end
end
local function current_fn()
  local node = current_node()
  local fn_node
  if (node and (node:type() == "function_declaration")) then
    fn_node = node
  else
    fn_node = find_ancestor_by_type(node, "function_declaration")
  end
  if not fn_node then
    return vim.notify("not in a function", vim.log.levels.WARN)
  elseif not field(fn_node, "body") then
    return vim.notify("extern function, no body", vim.log.levels.WARN)
  else
    return fn_node
  end
end
local function line_indent(row)
  return vim.api.nvim_buf_get_lines(0, row, (row + 1), false)[1]:match("^%s*")
end
local function replace_node(node, text)
  local sr, sc, er, ec = node:range()
  return vim.api.nvim_buf_set_text(0, sr, sc, er, ec, vim.split(text, "\n"))
end
local function insert_text(row, col, text)
  return vim.api.nvim_buf_set_text(0, row, col, row, col, vim.split(text, "\n"))
end
local function param_index(params, name)
  local found = nil
  for i = 0, (params:named_child_count() - 1) do
    if found then break end
    local p = params:named_child(i)
    if ((p:type() == "parameter") and (text_of(field(p, "name")) == name)) then
      found = i
    else
    end
  end
  return found
end
local function list_item_range(node)
  local nxt = node:next_named_sibling()
  local prev = node:prev_named_sibling()
  local sr, sc, er, ec = node:range()
  if nxt then
    local nr, nc = nxt:start()
    return {sr, sc, nr, nc}
  elseif prev then
    local pr, pc = prev:end_()
    return {pr, pc, er, ec}
  else
    return {sr, sc, er, ec}
  end
end
local function uses(node, name)
  local found = false
  for child in node:iter_children() do
    found = (found or ((child:type() == "identifier") and (text_of(child) == name)) or uses(child, name))
  end
  return found
end
local function has_self(params)
  local first = params:named_child(0)
  return (first and (text_of(field(first, "name")) == "self") and first)
end
local function call_of(ref)
  local parent = (ref and ref:parent())
  local callee
  if (parent and (parent:type() == "field_expression")) then
    callee = parent
  else
    callee = ref
  end
  local call = (callee and callee:parent())
  if (call and (call:type() == "call_expression") and (call:field("function")[1] == callee)) then
    return call, (callee ~= ref)
  else
    return nil
  end
end
local function edit_callers(fn_node, edit, what)
  local name_node = field(fn_node, "name")
  local row, col = name_node:start()
  local edits = {}
  for _, client in ipairs(vim.lsp.get_clients({bufnr = 0, name = "zls"})) do
    local enc = client.offset_encoding
    local line = vim.api.nvim_buf_get_lines(0, row, (row + 1), false)[1]
    local req = {textDocument = vim.lsp.util.make_text_document_params(0), position = {line = row, character = vim.str_utfindex(line, enc, col, false)}, context = {includeDeclaration = false}}
    local uri = vim.uri_from_bufnr(0)
    local ask
    local function _14_()
      local res = client:request_sync("textDocument/references", req, 2000, 0)
      return ((res and res.result) or {})
    end
    ask = _14_
    local first = ask()
    local refs
    local and_15_ = vim.startswith(text_of(fn_node), "pub ")
    if and_15_ then
      local function _16_(_241)
        return (_241.uri == uri)
      end
      and_15_ = vim.iter(first):all(_16_)
    end
    if and_15_ then
      vim.wait(300)
      refs = ask()
    else
      refs = first
    end
    for _0, loc in ipairs(refs) do
      local buf = vim.uri_to_bufnr(loc.uri)
      local _1 = vim.fn.bufload(buf)
      local parser = vim.treesitter.get_parser(buf, "zig", {error = false})
      local r = loc.range.start.line
      local text = vim.api.nvim_buf_get_lines(buf, r, (r + 1), false)[1]
      local c = vim.str_byteindex(text, enc, loc.range.start.character, false)
      if parser then
        parser:parse()
        local ref = parser:named_node_for_range({r, c, r, c})
        local call, member_3f = call_of(ref)
        local change = (call and edit(call, member_3f))
        if change then
          if not edits[buf] then
            edits[buf] = {}
          else
          end
          table.insert(edits[buf], change)
        else
        end
      else
      end
    end
  end
  local calls = 0
  for buf, list in pairs(edits) do
    local function _21_(a, b)
      return ((a[1] > b[1]) or ((a[1] == b[1]) and (a[2] > b[2])))
    end
    table.sort(list, _21_)
    for _, _22_ in ipairs(list) do
      local sr = _22_[1]
      local sc = _22_[2]
      local er = _22_[3]
      local ec = _22_[4]
      local text = _22_[5]
      calls = (calls + 1)
      vim.api.nvim_buf_set_text(buf, sr, sc, er, ec, vim.split(text, "\n"))
    end
  end
  if (calls > 0) then
    local _23_
    if (calls == 1) then
      _23_ = ""
    else
      _23_ = "s"
    end
    vim.notify((what .. " " .. calls .. " call" .. _23_))
  else
  end
  return {row, col}
end
local function add_arg(name, self_3f, count)
  local function _26_(call, member_3f)
    local args = field(call, "arguments")
    local n = args:named_child_count()
    local after_self = (self_3f and member_3f and (n == count) and (n > 0))
    local er, ec
    if after_self then
      er, ec = args:named_child(0):end_()
    else
      local ar, ac = args:start()
      er, ec = ar, (ac + 1)
    end
    local function _28_()
      if after_self then
        return (", " .. name)
      elseif (n == 0) then
        return name
      else
        return (name .. ", ")
      end
    end
    return {er, ec, er, ec, _28_()}
  end
  return _26_
end
local function remove_arg(index, self_3f, count)
  local function _29_(call, member_3f)
    local args = field(call, "arguments")
    local n = args:named_child_count()
    local i
    if (self_3f and member_3f and (n < count)) then
      i = (index - 1)
    else
      i = index
    end
    local arg = ((i >= 0) and (i < n) and args:named_child(i))
    if arg then
      local _let_31_ = list_item_range(arg)
      local sr = _let_31_[1]
      local sc = _let_31_[2]
      local er = _let_31_[3]
      local ec = _let_31_[4]
      return {sr, sc, er, ec, ""}
    else
      return nil
    end
  end
  return _29_
end
local function refind_fn(row, col)
  local parser = vim.treesitter.get_parser(0, "zig")
  parser:parse()
  return find_ancestor_by_type(parser:named_node_for_range({row, col, row, col}), "function_declaration")
end
local function add_discard(fn_node, name)
  local body = field(fn_node, "body")
  local _, _0, end_row = body:range()
  local brow, bcol = body:start()
  local indent = line_indent(fn_node:start())
  local one_line = (brow == end_row)
  if not uses(body, name) then
    local _33_
    if one_line then
      _33_ = ("\n" .. indent)
    else
      _33_ = ""
    end
    return insert_text(brow, (bcol + 1), ("\n" .. indent .. "    _ = " .. name .. ";" .. _33_))
  else
    return nil
  end
end
local function add_param(found, name, type)
  local params = child_of_type(found, "parameters")
  local _let_36_ = edit_callers(found, add_arg(name, has_self(params), params:named_child_count()), ("added " .. name .. " to"))
  local row = _let_36_[1]
  local col = _let_36_[2]
  local fn_node = refind_fn(row, col)
  local params0 = child_of_type(fn_node, "parameters")
  local prow, pcol = params0:start()
  local param = (name .. ": " .. type)
  add_discard(fn_node, name)
  local first = has_self(params0)
  if first then
    local srow, scol = first:end_()
    return insert_text(srow, scol, (", " .. param))
  else
    local function _37_()
      if (0 == params0:named_child_count()) then
        return param
      else
        return (param .. ", ")
      end
    end
    return insert_text(prow, (pcol + 1), _37_())
  end
end
local function drop_param(row, col, name, index)
  local fn_node = refind_fn(row, col)
  local body = field(fn_node, "body")
  local brow, _ = body:start()
  local _0, _1, erow = body:range()
  for r = erow, brow, -1 do
    if vim.api.nvim_buf_get_lines(0, r, (r + 1), false)[1]:match(("^%s*_ = " .. name .. ";%s*$")) then
      vim.api.nvim_buf_set_lines(0, r, (r + 1), false, {})
    else
    end
  end
  do
    local _let_40_ = list_item_range(child_of_type(fn_node, "parameters"):named_child(index))
    local sr = _let_40_[1]
    local sc = _let_40_[2]
    local er = _let_40_[3]
    local ec = _let_40_[4]
    vim.api.nvim_buf_set_text(0, sr, sc, er, ec, {""})
  end
  local body0 = field(refind_fn(row, col), "body")
  if text_of(body0):match("^{%s*}$") then
    replace_node(body0, "{}")
  else
  end
  if uses(body0, name) then
    return vim.notify((name .. " is still used in the function"), vim.log.levels.WARN)
  else
    return nil
  end
end
local function remove_param(found, name, index)
  local params = child_of_type(found, "parameters")
  local _let_43_ = edit_callers(found, remove_arg(index, has_self(params), params:named_child_count()), ("took " .. name .. " out of"))
  local row = _let_43_[1]
  local col = _let_43_[2]
  return drop_param(row, col, name, index)
end
local function zig_toggle_param(name, type)
  local found = current_fn()
  local params = (found and child_of_type(found, "parameters"))
  local index = (params and param_index(params, name))
  if not params then
    return nil
  elseif index then
    return remove_param(found, name, index)
  else
    return add_param(found, name, type)
  end
end
local function returned_errors(body)
  local names = {}
  local function walk(node, in_return)
    for child in node:iter_children() do
      local case_45_ = child:type()
      if (case_45_ == "function_declaration") then
      else
        local and_46_ = (case_45_ == "error_type")
        if and_46_ then
          and_46_ = in_return
        end
        if and_46_ then
          table.insert(names, text_of(child:named_child(0)))
        elseif (nil ~= case_45_) then
          local t = case_45_
          walk(child, (in_return or (t == "return_expression")))
        else
        end
      end
    end
    return nil
  end
  walk(body, false)
  return names
end
local function set_members(set_node)
  local tbl_26_ = {}
  local i_27_ = 0
  for child in set_node:iter_children() do
    local val_28_
    if (child:type() == "identifier") then
      val_28_ = text_of(child)
    else
      val_28_ = nil
    end
    if (nil ~= val_28_) then
      i_27_ = (i_27_ + 1)
      tbl_26_[i_27_] = val_28_
    else
    end
  end
  return tbl_26_
end
local function merge(existing, found)
  local seen
  do
    local tbl_21_ = {}
    for _, n in ipairs(existing) do
      local k_22_, v_23_ = n, true
      if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
        tbl_21_[k_22_] = v_23_
      else
      end
    end
    seen = tbl_21_
  end
  local out
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, n in ipairs(existing) do
      local val_28_ = n
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    out = tbl_26_
  end
  for _, n in ipairs(found) do
    if not seen[n] then
      seen[n] = true
      table.insert(out, n)
    else
    end
  end
  return out
end
local function find_set_decl(fn_node, name)
  local found = nil
  for child in fn_node:parent():iter_children() do
    local or_54_ = found
    if not or_54_ then
      if ((child:type() == "variable_declaration") and (text_of(child:named_child(0)) == name) and (child:named_child(1):type() == "error_set_declaration")) then
        or_54_ = child:named_child(1)
      else
        or_54_ = nil
      end
    end
    found = or_54_
  end
  return found
end
local function insert_set_decl(fn_node, decl)
  local row = fn_node:start()
  while ((row > 0) and vim.api.nvim_buf_get_lines(0, (row - 1), row, false)[1]:match("^%s*///")) do
    row = (row - 1)
  end
  return vim.api.nvim_buf_set_lines(0, row, row, false, {(line_indent(fn_node:start()) .. decl)})
end
local function zig_gen_errs()
  local fn_node = current_fn()
  if fn_node then
    local name = (text_of(field(fn_node, "name")) .. "_errors")
    local ret = field(fn_node, "type")
    local err = ((ret:type() == "error_union_type") and field(ret, "error"))
    local decl_set = find_set_decl(fn_node, name)
    local inline_set = (err and (err:type() == "error_set_declaration") and err)
    local found = returned_errors(field(fn_node, "body"))
    local members
    local _56_
    if decl_set then
      _56_ = set_members(decl_set)
    elseif inline_set then
      _56_ = set_members(inline_set)
    else
      _56_ = {}
    end
    members = merge(_56_, found)
    local set_text
    if (1 == #members) then
      set_text = ("error{" .. members[1] .. "}")
    else
      set_text = ("error{ " .. table.concat(members, ", ") .. " }")
    end
    local pub
    if vim.startswith(text_of(fn_node), "pub ") then
      pub = "pub "
    else
      pub = ""
    end
    if (0 == #members) then
      return vim.notify("no return error.X in this function")
    elseif (err and not inline_set and (text_of(err) ~= name)) then
      return vim.notify(("returns " .. text_of(err) .. ", left alone"))
    else
      if not err then
        local _60_
        if (ret:type() == "error_union_type") then
          _60_ = text_of(field(ret, "ok"))
        else
          _60_ = text_of(ret)
        end
        replace_node(ret, (name .. "!" .. _60_))
      elseif inline_set then
        replace_node(inline_set, name)
      else
      end
      if decl_set then
        return replace_node(decl_set, set_text)
      else
        return insert_set_decl(fn_node, (pub .. "const " .. name .. " = " .. set_text .. ";"))
      end
    end
  else
    return nil
  end
end
local function generated_set(fn_node)
  local name = (text_of(field(fn_node, "name")) .. "_errors")
  local ret = field(fn_node, "type")
  local err = ((ret:type() == "error_union_type") and field(ret, "error"))
  local errset = (err and (text_of(err) == name) and find_set_decl(fn_node, name))
  if errset then
    return errset, ret
  else
    return nil
  end
end
local function zig_remove_errs()
  local fn_node = current_fn()
  if fn_node then
    local errset, ret = generated_set(fn_node)
    if not errset then
      return vim.notify("no generated error set on this function")
    else
      local sr, _, er, _0 = errset:parent():range()
      replace_node(ret, ("!" .. text_of(field(ret, "ok"))))
      return vim.api.nvim_buf_set_lines(0, sr, (er + 1), false, {})
    end
  else
    return nil
  end
end
local function call_at(node)
  if not node then
    return nil
  elseif ((node:type() == "try_expression") and (node:named_child(0):type() == "call_expression")) then
    return node:named_child(0)
  elseif (node:type() == "call_expression") then
    return node
  else
    return find_ancestor_by_type(node, "call_expression")
  end
end
local function tried_3f(call)
  local parent = call:parent()
  return (parent and (parent:type() == "try_expression") and parent)
end
local function zig_toggle_try()
  local call = call_at(current_node())
  local try = (call and tried_3f(call))
  if not call then
    return vim.notify("not in a call")
  elseif try then
    local tr, tc = try:start()
    local cr, cc = call:start()
    return vim.api.nvim_buf_set_text(0, tr, tc, cr, cc, {""})
  else
    local cr, cc = call:start()
    return insert_text(cr, cc, "try ")
  end
end
local function zig_toggle(flag, label)
  vim.g[flag] = not vim.g[flag]
  local _71_
  if vim.g[flag] then
    _71_ = "on"
  else
    _71_ = "off"
  end
  return vim.notify((label .. " on save: " .. _71_))
end
local containers = {struct_declaration = "struct", union_declaration = "union", enum_declaration = "enum"}
local function container_at(node)
  if not node then
    return nil
  elseif containers[node:type()] then
    return node
  elseif (node:type() == "variable_declaration") then
    local value = node:named_child(1)
    if (value and containers[value:type()]) then
      return value
    else
      return container_at(node:parent())
    end
  else
    return container_at(node:parent())
  end
end
local function container_name(node)
  local parent = node:parent()
  if (parent:type() == "variable_declaration") then
    return text_of(parent:named_child(0))
  else
    return nil
  end
end
local function decl_value(type)
  local name = (type:match("([%w_]+)$") or type)
  local tree = vim.treesitter.get_parser(0, "zig"):parse()[1]
  local query = vim.treesitter.query.parse("zig", "(variable_declaration . (identifier) @name)")
  local found = nil
  for _, decl in query:iter_captures(tree:root(), 0) do
    local or_76_ = found
    if not or_76_ then
      if (text_of(decl) == name) then
        or_76_ = decl:parent():named_child(1)
      else
        or_76_ = nil
      end
    end
    found = or_76_
  end
  return found
end
local function decl_init(decl)
  local last = decl:named_child((decl:named_child_count() - 1))
  local type = field(decl, "type")
  if ((decl:type() == "variable_declaration") and last and not (type and last:equal(type))) then
    return last
  else
    return nil
  end
end
local function resolve(type)
  local function alias(name)
    local value = (name:match("[%w_]+$"):match("^%u") and decl_value(name))
    if (value and ((value:type() == "identifier") or (value:type() == "field_expression") or (value:type() == "call_expression"))) then
      return text_of(value)
    else
      return nil
    end
  end
  local out = type
  for _ = 1, 4 do
    if out:find("fn%s*%(") then break end
    out = out:gsub("[%a_][%w_%.]*", alias)
  end
  return out
end
local function default_3f(child)
  local found = false
  for c in child:iter_children() do
    found = (found or (c:type() == "="))
  end
  return found
end
local function container_fields(node)
  local tbl_26_ = {}
  local i_27_ = 0
  for child in node:iter_children() do
    local val_28_
    do
      local name = field(child, "name")
      local type = field(child, "type")
      if ((child:type() == "container_field") and not child:has_error() and (text_of(name) ~= "_")) then
        val_28_ = {name = text_of(name), type = (type and resolve(text_of(type))), text = (type and text_of(type)), default = default_3f(child)}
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
  return tbl_26_
end
local function container_method(node, name)
  local found = nil
  for child in node:iter_children() do
    local or_82_ = found
    if not or_82_ then
      if ((child:type() == "function_declaration") and (text_of(field(child, "name")) == name)) then
        or_82_ = child
      else
        or_82_ = nil
      end
    end
    found = or_82_
  end
  return found
end
local function formats_3f(type, self_name)
  local or_84_ = (type == self_name)
  if not or_84_ then
    local value = decl_value(type)
    or_84_ = (value and containers[value:type()] and container_method(value, "format") and true)
  end
  return or_84_
end
local function enum_3f(type)
  local value = decl_value(type)
  return (value and (value:type() == "enum_declaration"))
end
local function error_set_3f(type)
  local or_86_ = (type == "anyerror") or vim.startswith(type, "error{")
  if not or_86_ then
    local value = decl_value(type)
    or_86_ = (value and (value:type() == "error_set_declaration"))
  end
  return or_86_
end
local function spec(type, self_name)
  if type:match("^%?") then
    local inner = spec(type:sub(2), self_name)
    if (inner == "any") then
      return "any"
    else
      return ("?" .. inner)
    end
  elseif (type:match("^%[.-%]%s*const%s+u8$") or type:match("^%[.-%]u8$")) then
    return "s"
  elseif (type:match("^[iuf]%d+$") or type:match("^[iu]size$") or type:match("^comptime_") or type:match("^c_")) then
    return "d"
  elseif error_set_3f(type) then
    return "t"
  elseif formats_3f(type, self_name) then
    return "f"
  elseif enum_3f(type) then
    return "t"
  else
    return "any"
  end
end
local function type_args(type)
  local inner = (type:match("%((.*)%)$") or "")
  local args = {}
  local depth = 0
  local start = 1
  for i = 1, #inner do
    local c = inner:sub(i, i)
    if c:match("[%(%[{]") then
      depth = (depth + 1)
    elseif c:match("[%)%]}]") then
      depth = (depth - 1)
    elseif ((c == ",") and (depth == 0)) then
      table.insert(args, vim.trim(inner:sub(start, (i - 1))))
      start = (i + 1)
    else
    end
  end
  table.insert(args, vim.trim(inner:sub(start)))
  return args
end
local function pointee(type)
  return (type:match("^%*const%s+(.+)$") or type:match("^%*(.+)$"))
end
local function collection(type)
  local bare = (pointee(type) or type)
  local name = bare:match("^([%w_%.]+)%(")
  local args = type_args(bare)
  if not name then
    local inner, elem = bare:match("^%[([^%]]*)%]%s*(.+)$")
    local elem0 = (elem and elem:gsub("^const%s+", ""))
    if (elem0 and not inner:find("*", 1, true) and (elem0 ~= "u8")) then
      return {kind = "slice", elem = elem0}
    else
      return nil
    end
  elseif (name:match("ArrayList%w*$") or name:match("array_list%.%w+$")) then
    return {kind = "list", elem = args[1]}
  elseif name:match("String%w*HashMap%w*$") then
    return {kind = "map", key = "[]const u8", value = args[1]}
  elseif (name:match("HashMap%w*$") or name:match("hash_map%.%w+$")) then
    return {kind = "map", key = args[1], value = args[2]}
  else
    return nil
  end
end
local function deref(expr, type)
  local to = pointee(type)
  if (to and (to ~= "anyopaque") and not collection(type)) then
    return deref((expr .. ".*"), to)
  else
    return expr, type
  end
end
local function optional_collection(type)
  return (type:match("^%?") and collection(type:sub(2)) and type:sub(2))
end
local function indent_lines(lines)
  local tbl_26_ = {}
  local i_27_ = 0
  for _, line in ipairs(lines) do
    local val_28_ = ("    " .. line)
    if (nil ~= val_28_) then
      i_27_ = (i_27_ + 1)
      tbl_26_[i_27_] = val_28_
    else
    end
  end
  return tbl_26_
end
local function unwrap(expr, inner, value_lines, null_line)
  local tmp_9_ = {("if (" .. expr .. ") |some| {")}
  vim.list_extend(tmp_9_, indent_lines(value_lines("some", inner)))
  table.insert(tmp_9_, ("} else " .. null_line))
  return tmp_9_
end
local function format_value(expr, type, self_name)
  local expr0, type0 = deref(expr, type)
  local inner = optional_collection(type0)
  local case_95_ = collection(type0)
  if ((_G.type(case_95_) == "table") and (case_95_.kind == "map") and (nil ~= case_95_.key) and (nil ~= case_95_.value)) then
    local key = case_95_.key
    local value = case_95_.value
    local k, ktype = deref("e.key_ptr.*", key)
    local v, vtype = deref("e.value_ptr.*", value)
    return {"try w.writeAll(\"{ \");", "{", ("    var it = " .. expr0 .. ".iterator();"), "    var i: usize = 0;", "    while (it.next()) |e| : (i += 1) {", "        if (i != 0) try w.writeAll(\", \");", ("        try w.print(\"{" .. spec(ktype, self_name) .. "}: {" .. spec(vtype, self_name) .. "}\", .{ " .. k .. ", " .. v .. " });"), "    }", "}", "try w.writeAll(\" }\");"}
  elseif ((_G.type(case_95_) == "table") and (case_95_.kind == "list") and (case_95_.elem == "u8")) then
    return {("try w.print(\"{s}\", .{" .. expr0 .. ".items});")}
  elseif ((_G.type(case_95_) == "table") and (nil ~= case_95_.kind) and (nil ~= case_95_.elem)) then
    local kind = case_95_.kind
    local elem = case_95_.elem
    local item, itype = deref("item", elem)
    local _96_
    if (kind == "list") then
      _96_ = ".items"
    else
      _96_ = ""
    end
    return {"try w.writeAll(\"[\");", ("for (" .. expr0 .. _96_ .. ", 0..) |item, i| {"), "    if (i != 0) try w.writeAll(\", \");", ("    try w.print(\"{" .. spec(itype, self_name) .. "}\", .{" .. item .. "});"), "}", "try w.writeAll(\"]\");"}
  else
    local _ = case_95_
    if inner then
      local function _98_(_241, _242)
        return format_value(_241, _242, self_name)
      end
      return unwrap(expr0, inner, _98_, "try w.writeAll(\"null\");")
    else
      return {("try w.print(\"{" .. spec(type0, self_name) .. "}\", .{" .. expr0 .. "});")}
    end
  end
end
local function json_value(expr, type)
  local expr0, type0 = deref(expr, type)
  local inner = optional_collection(type0)
  local case_101_ = collection(type0)
  if ((_G.type(case_101_) == "table") and (case_101_.kind == "map") and (nil ~= case_101_.key)) then
    local key = case_101_.key
    if (spec(key) == "s") then
      return {"{", "    try jws.beginObject();", ("    var it = " .. expr0 .. ".iterator();"), "    while (it.next()) |e| {", "        try jws.objectField(e.key_ptr.*);", "        try jws.write(e.value_ptr.*);", "    }", "    try jws.endObject();", "}"}
    else
      return {"{", "    try jws.beginArray();", ("    var it = " .. expr0 .. ".iterator();"), "    while (it.next()) |e| {", "        try jws.beginArray();", "        try jws.write(e.key_ptr.*);", "        try jws.write(e.value_ptr.*);", "        try jws.endArray();", "    }", "    try jws.endArray();", "}"}
    end
  elseif ((_G.type(case_101_) == "table") and (case_101_.kind == "list")) then
    return {("try jws.write(" .. expr0 .. ".items);")}
  else
    local _ = case_101_
    if inner then
      return unwrap(expr0, inner, json_value, "try jws.write(null);")
    else
      return {("try jws.write(" .. expr0 .. ");")}
    end
  end
end
local function wrap_value(before, lines, after)
  local out = vim.list_slice(lines)
  local write
  local function _105_(_241)
    return ("try w.writeAll(\"" .. _241 .. "\");")
  end
  write = _105_
  local written
  local function _106_(_241)
    return _241:match("^try w%.writeAll%(\"(.*)\"%);$")
  end
  written = _106_
  local first = written(out[1])
  local last = written(out[#out])
  if first then
    out[1] = write((before .. first))
  else
    table.insert(out, 1, write(before))
  end
  if (after ~= "") then
    if last then
      out[#out] = write((last .. after))
    else
      table.insert(out, write(after))
    end
  else
  end
  return out
end
local function complex_3f(type)
  local _, type0 = deref("", type)
  return (collection(type0) or optional_collection(type0))
end
local function nonexhaustive_3f(node)
  local found = false
  for child in node:iter_children() do
    found = (found or ((child:type() == "container_field") and (text_of(field(child, "name")) == "_")))
  end
  return found
end
local function hidden_3f(type)
  return ((type == "std.mem.Allocator") or (type == "std.Io") or (type == "std.Random") or type:find("fn%s*%("))
end
local function no_value_3f(f)
  return (not f.type or (f.type == "void") or hidden_3f(f.type))
end
local function merge_writes(lines)
  local out = {}
  local escape
  local function _110_(_241)
    return (_241:gsub("{", "{{"):gsub("}", "}}"))
  end
  escape = _110_
  for _, line in ipairs(lines) do
    local prev = out[#out]
    local pi, pw
    if prev then
      pi, pw = prev:match("^(%s*)try w%.writeAll%(\"(.*)\"%);$")
    else
      pi, pw = nil
    end
    local li, lw = line:match("^(%s*)try w%.writeAll%(\"(.*)\"%);$")
    local pp, pf, pa
    if prev then
      pp, pf, pa = prev:match("^(%s*)try w%.print%(\"(.*)\", (%.{.*})%);$")
    else
      pp, pf, pa = nil
    end
    local lp, lf, la = line:match("^(%s*)try w%.print%(\"(.*)\", (%.{.*})%);$")
    if (pw and lw and (pi == li)) then
      out[#out] = (li .. "try w.writeAll(\"" .. pw .. lw .. "\");")
    elseif (pw and lf and (pi == lp)) then
      out[#out] = (lp .. "try w.print(\"" .. escape(pw) .. lf .. "\", " .. la .. ");")
    elseif (pf and lw and (pp == li)) then
      out[#out] = (li .. "try w.print(\"" .. pf .. escape(lw) .. "\", " .. pa .. ");")
    else
      table.insert(out, line)
    end
  end
  return out
end
local function format_struct(name, fields)
  local shown
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, f in ipairs(fields) do
      local val_28_
      if not no_value_3f(f) then
        val_28_ = f
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    shown = tbl_26_
  end
  local any_complex
  do
    local any = false
    for _, f in ipairs(shown) do
      any = (any or complex_3f(f.type))
    end
    any_complex = any
  end
  local exprs
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, f in ipairs(shown) do
      local val_28_ = {deref(("self." .. f.name), f.type)}
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    exprs = tbl_26_
  end
  local parts
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for i, f in ipairs(shown) do
      local val_28_ = ("." .. f.name .. " = {" .. spec(exprs[i][2], name) .. "}")
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    parts = tbl_26_
  end
  local args
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, _118_ in ipairs(exprs) do
      local expr = _118_[1]
      local val_28_ = expr
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    args = tbl_26_
  end
  local text = ((name or "") .. "{{ " .. table.concat(parts, ", ") .. " }}")
  if (0 == #shown) then
    return {("try w.writeAll(\"" .. (name or "") .. "{}\");")}
  elseif any_complex then
    local lines = {("try w.writeAll(\"" .. (name or "") .. "{ \");")}
    for i, f in ipairs(shown) do
      local label
      local _120_
      if (i == 1) then
        _120_ = ""
      else
        _120_ = ", "
      end
      label = (_120_ .. "." .. f.name .. " = ")
      if complex_3f(f.type) then
        vim.list_extend(lines, wrap_value(label, format_value(("self." .. f.name), f.type, name), ""))
      else
        table.insert(lines, ("try w.print(\"" .. label .. "{" .. spec(exprs[i][2], name) .. "}\", .{" .. args[i] .. "});"))
      end
    end
    table.insert(lines, "try w.writeAll(\" }\");")
    return lines
  elseif (#args > 3) then
    local lines = {("try w.print(\"" .. text .. "\", .{")}
    for _, a in ipairs(args) do
      table.insert(lines, ("    " .. a .. ","))
    end
    table.insert(lines, "});")
    return lines
  else
    return {("try w.print(\"" .. text .. "\", .{ " .. table.concat(args, ", ") .. " });")}
  end
end
local function format_union(name, fields)
  local lines = {"switch (self) {"}
  for _, f in ipairs(fields) do
    if no_value_3f(f) then
      table.insert(lines, ("    ." .. f.name .. " => try w.writeAll(\"" .. f.name .. "\"),"))
    elseif complex_3f(f.type) then
      table.insert(lines, ("    ." .. f.name .. " => |v| {"))
      vim.list_extend(lines, indent_lines(indent_lines(wrap_value((f.name .. "("), format_value("v", f.type, name), ")"))))
      table.insert(lines, "    },")
    else
      local expr, type = deref("v", f.type)
      table.insert(lines, ("    ." .. f.name .. " => |v| try w.print(\"" .. f.name .. "({" .. spec(type, name) .. "})\", .{" .. expr .. "}),"))
    end
  end
  table.insert(lines, "}")
  return lines
end
local function format_body(kind, node, name, fields)
  if (kind == "enum") then
    if nonexhaustive_3f(node) then
      return {"if (std.enums.tagName(@This(), self)) |tag| {", "    try w.writeAll(tag);", "} else {", "    try w.print(\"{d}\", .{@backingInt(self)});", "}"}
    else
      return {"try w.writeAll(@tagName(self));"}
    end
  elseif (kind == "union") then
    return merge_writes(format_union(name, fields))
  elseif (kind == "struct") then
    return merge_writes(format_struct(name, fields))
  else
    return nil
  end
end
local function json_body(kind, node, _, fields)
  if (kind == "enum") then
    if nonexhaustive_3f(node) then
      return {"if (std.enums.tagName(@This(), self)) |tag| {", "    try jws.write(tag);", "} else {", "    try jws.write(@backingInt(self));", "}"}
    else
      return {"try jws.write(@tagName(self));"}
    end
  elseif (kind == "union") then
    local lines = {"switch (self) {"}
    for _0, f in ipairs(fields) do
      if no_value_3f(f) then
        table.insert(lines, ("    ." .. f.name .. " => try jws.write(\"" .. f.name .. "\"),"))
      else
        table.insert(lines, ("    ." .. f.name .. " => |v| {"))
        table.insert(lines, "        try jws.beginObject();")
        table.insert(lines, ("        try jws.objectField(\"" .. f.name .. "\");"))
        vim.list_extend(lines, indent_lines(indent_lines(json_value("v", f.type))))
        table.insert(lines, "        try jws.endObject();")
        table.insert(lines, "    },")
      end
    end
    table.insert(lines, "}")
    return lines
  elseif (kind == "struct") then
    local lines = {"try jws.beginObject();"}
    for _0, f in ipairs(fields) do
      if not no_value_3f(f) then
        table.insert(lines, ("try jws.objectField(\"" .. f.name .. "\");"))
        vim.list_extend(lines, json_value(("self." .. f.name), f.type))
      else
      end
    end
    table.insert(lines, "try jws.endObject();")
    return lines
  else
    return nil
  end
end
local function method_lines(signature, body, uses_self, indent)
  local lines
  local _131_
  if uses_self then
    _131_ = signature
  else
    _131_ = signature:gsub("self: ", "_: ", 1)
  end
  lines = {(indent .. "pub fn " .. _131_ .. " {")}
  for _, line in ipairs(body) do
    table.insert(lines, (indent .. "    " .. line))
  end
  table.insert(lines, (indent .. "}"))
  return lines
end
local function insert_method(node, lines)
  local children
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for child in node:iter_children() do
      local val_28_
      if not child:has_error() then
        val_28_ = child
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    children = tbl_26_
  end
  local close = children[#children]
  local last = children[(#children - 1)]
  local code
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, c in ipairs(children) do
      local val_28_
      if (c:type() ~= "comment") then
        val_28_ = c
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    code = tbl_26_
  end
  local last_code = code[(#code - 1)]
  local er, ec = last:end_()
  local cr, cc = close:start()
  local indent = line_indent(node:start())
  local text
  local _137_
  if (last:type() == "{") then
    _137_ = "\n"
  else
    _137_ = "\n\n"
  end
  text = (_137_ .. table.concat(lines, "\n") .. "\n" .. indent)
  vim.api.nvim_buf_set_text(0, er, ec, cr, cc, vim.split(text, "\n"))
  if (last_code:type() == "container_field") then
    local fr, fc = last_code:end_()
    return insert_text(fr, fc, ",")
  else
    return nil
  end
end
local methods = {format = {signature = "format(self: @This(), w: *std.Io.Writer) std.Io.Writer.Error!void", body = format_body}, jsonStringify = {signature = "jsonStringify(self: @This(), jws: anytype) !void", body = json_body}}
local function untagged_3f(kind, node)
  return ((kind == "union") and not text_of(node):match("^[^{]*%("))
end
local function tuple_3f(kind, fields)
  local and_140_ = (kind == "struct")
  if and_140_ then
    local any = false
    for _, f in ipairs(fields) do
      any = (any or not f.type)
    end
    and_140_ = any
  end
  return and_140_
end
local function generates_3f(node)
  local kind = containers[node:type()]
  return not (untagged_3f(kind, node) or tuple_3f(kind, container_fields(node)))
end
local function gen_method(node, method)
  local kind = containers[node:type()]
  local fields = container_fields(node)
  local uses_self
  local or_141_ = (kind ~= "struct")
  if not or_141_ then
    local any = false
    for _, f in ipairs(fields) do
      any = (any or not no_value_3f(f))
    end
    or_141_ = any
  end
  uses_self = or_141_
  local _let_142_ = methods[method]
  local signature = _let_142_.signature
  local body = _let_142_.body
  local existing = container_method(node, method)
  local indent = (line_indent(node:start()) .. "    ")
  local lines = method_lines(signature, body(kind, node, container_name(node), fields), uses_self, indent)
  if existing then
    local sr, sc, er, ec = existing:range()
    lines[1] = lines[1]:sub((#indent + 1))
    return vim.api.nvim_buf_set_text(0, sr, sc, er, ec, lines)
  else
    return insert_method(node, lines)
  end
end
local function zig_gen_method(method)
  local node = container_at(current_node())
  local kind = (node and containers[node:type()])
  if not node then
    return vim.notify("not in a struct, union or enum", vim.log.levels.WARN)
  elseif untagged_3f(kind, node) then
    return vim.notify("untagged union, nothing to switch on", vim.log.levels.WARN)
  elseif tuple_3f(kind, container_fields(node)) then
    return vim.notify("tuple struct, its fields have no names", vim.log.levels.WARN)
  else
    return gen_method(node, method)
  end
end
local function used_types(node)
  local found = {}
  for _, f in ipairs(container_fields(node)) do
    if not no_value_3f(f) then
      for name in f.type:gmatch("[%a_][%w_%.]*") do
        local value = decl_value(name)
        if (value and containers[value:type()]) then
          table.insert(found, value)
        else
        end
      end
    else
    end
  end
  return found
end
local function cascade(node, method)
  local order = {}
  local seen = {}
  local function visit(n)
    if not seen[n:id()] then
      seen[n:id()] = true
      for _, t in ipairs(used_types(n)) do
        visit(t)
      end
      if ((n == node) or (generates_3f(n) and not container_method(n, method))) then
        return table.insert(order, n)
      else
        return nil
      end
    else
      return nil
    end
  end
  visit(node)
  return order
end
local cascade_ns = vim.api.nvim_create_namespace("zig_cascade")
local function zig_cascade_method(method)
  local node = container_at(current_node())
  local marks
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, n in ipairs(cascade(node, method)) do
      local val_28_
      do
        local row, col = n:start()
        val_28_ = vim.api.nvim_buf_set_extmark(0, cascade_ns, row, col, {})
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    marks = tbl_26_
  end
  for _, mark in ipairs(marks) do
    local _let_150_ = vim.api.nvim_buf_get_extmark_by_id(0, cascade_ns, mark, {})
    local row = _let_150_[1]
    local col = _let_150_[2]
    local parser = vim.treesitter.get_parser(0, "zig")
    parser:parse()
    gen_method(container_at(parser:named_node_for_range({row, col, row, col})), method)
  end
  vim.api.nvim_buf_clear_namespace(0, cascade_ns, 0, -1)
  local _151_
  if (1 == #marks) then
    _151_ = ""
  else
    _151_ = "s"
  end
  return vim.notify((method .. " on " .. #marks .. " type" .. _151_))
end
local function allocator_3f(type)
  return ((type == "std.mem.Allocator") or (type == "mem.Allocator"))
end
local function allocator_text_3f(text)
  return (text:match("Allocator$") and (allocator_3f(text) or allocator_3f(resolve(text))))
end
local function owner(type)
  local name = (type:match("^([%w_%.]+)%(") or type)
  local value = (not vim.startswith(name, "std.") and name:match("%u%w*$") and decl_value(name))
  if (value and containers[value:type()]) then
    return nil
  elseif (name:match("Managed$") or (name == "std.BufMap") or (name == "std.BufSet") or (name:match("HashMap$") and not name:match("ArrayHashMap$")) or name:match("ArenaAllocator$") or name:match("DynamicBitSet$")) then
    return "managed"
  elseif (name:match("ArrayList%w*$") or name:match("array_list%.%w+$") or name:match("HashMap%w*$") or name:match("hash_map%.%w+$") or name:match("Deque$") or name:match("Dequeue$") or name:match("PriorityQueue$") or name:match("DynamicBitSetUnmanaged$")) then
    return "unmanaged"
  else
    return nil
  end
end
local function owner_init(type, alloc)
  local name = (type:match("^([%w_%.]+)%(") or type)
  local case_154_ = owner(type)
  if (case_154_ == "unmanaged") then
    if name:match("DynamicBitSetUnmanaged$") then
      return ".{}"
    else
      return ".empty"
    end
  elseif (case_154_ == "managed") then
    if not name:match("DynamicBitSet$") then
      return (".init(" .. alloc .. ")")
    else
      return nil
    end
  else
    return nil
  end
end
local function list_elem(type)
  local list = (not type:match("MultiArrayList%(") and collection(type))
  if (list and (list.kind == "list")) then
    return list.elem
  else
    return nil
  end
end
local function deinit_of(type)
  local value = (type:match("^[%w_%.]+$") and decl_value(type))
  return (value and containers[value:type()] and container_method(value, "deinit"))
end
local function allocator_field(fields)
  local found = nil
  for _, f in ipairs(fields) do
    found = (found or (f.type and allocator_3f(f.type) and f.name))
  end
  return found
end
local function deinit_args(fn_node, alloc)
  local params = child_of_type(fn_node, "parameters")
  local args = {}
  local missing = nil
  local needs = false
  for i = 1, (params:named_child_count() - 1) do
    local p = params:named_child(i)
    local type = field(p, "type")
    if (type and allocator_text_3f(text_of(type))) then
      needs = true
      table.insert(args, alloc)
    else
      missing = (missing or text_of(field(p, "name")))
    end
  end
  return table.concat(args, ", "), missing, needs
end
local function wrap_free(head, item, spelled, body)
  local notes
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, l in ipairs(body) do
      local val_28_
      if l:match("^//") then
        val_28_ = (l:gsub(("TODO: " .. item .. "%."), ("TODO: " .. spelled .. ".")))
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    notes = tbl_26_
  end
  local code
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, l in ipairs(body) do
      local val_28_
      if not l:match("^//") then
        val_28_ = l
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    code = tbl_26_
  end
  if (1 == #code) then
    table.insert(notes, (head .. " " .. code[1]))
  elseif (1 < #code) then
    table.insert(notes, (head .. " {"))
    vim.list_extend(notes, indent_lines(code))
    table.insert(notes, "}")
  else
  end
  return notes
end
local function pick_name(taken, names)
  local name
  do
    local found = nil
    for _, n in ipairs(names) do
      local or_165_ = found
      if not or_165_ then
        if not taken[n] then
          or_165_ = n
        else
          or_165_ = nil
        end
      end
      found = or_165_
    end
    name = found
  end
  taken[name] = true
  return name
end
local function free_lines(expr, type, alloc, taken)
  local inner = type:match("^%?(.+)$")
  local own = deinit_of(type)
  local elem = list_elem(type)
  local item
  local function _167_()
    return pick_name(taken, {"v", "item", "v2", "v3", "v4", "v5"})
  end
  item = _167_
  local lines = {}
  if inner then
    local v = item()
    vim.list_extend(lines, wrap_free(("if (" .. expr .. ") |*" .. v .. "|"), v, (expr .. ".?"), free_lines(v, inner, alloc, taken)))
  elseif pointee(type) then
  elseif own then
    local args, missing = deinit_args(own, alloc)
    local function _168_()
      if missing then
        return ("// TODO: " .. expr .. ".deinit needs " .. missing)
      else
        return (expr .. ".deinit(" .. args .. ");")
      end
    end
    table.insert(lines, _168_())
  elseif owner(type) then
    if (elem and (elem:match("^%[%]") or elem:match("^%[:"))) then
      local s = pick_name(taken, {"s", "str", "s2"})
      table.insert(lines, ("for (" .. expr .. ".items) |" .. s .. "| " .. alloc .. ".free(" .. s .. ");"))
    elseif elem then
      local v = item()
      vim.list_extend(lines, wrap_free(("for (" .. expr .. ".items) |*" .. v .. "|"), v, (expr .. ".items[i]"), free_lines(v, elem, alloc, taken)))
    else
    end
    local _170_
    if (owner(type) == "managed") then
      _170_ = ""
    else
      _170_ = alloc
    end
    table.insert(lines, (expr .. ".deinit(" .. _170_ .. ");"))
  else
  end
  return lines
end
local function word_3f(line, name)
  return line:find(("%f[%w_]" .. name .. "%f[^%w_]"))
end
local primitives = {type = true, void = true, bool = true, anytype = true, anyerror = true, anyopaque = true, anyframe = true, noreturn = true, usize = true, isize = true, comptime_int = true, comptime_float = true, ["true"] = true, ["false"] = true, null = true, undefined = true}
local function primitive_3f(name)
  return (primitives[name] or name:match("^[iuf]%d+$") or name:match("^c_%l+$"))
end
local function scope_names(node)
  local out = {}
  local n = node
  while n do
    for child in n:iter_children() do
      local name
      do
        local case_173_ = child:type()
        if (case_173_ == "function_declaration") then
          name = field(child, "name")
        elseif (case_173_ == "variable_declaration") then
          name = child:named_child(0)
        else
          name = nil
        end
      end
      if name then
        out[text_of(name)] = true
      else
      end
    end
    if (n:type() == "function_declaration") then
      for p in child_of_type(n, "parameters"):iter_children() do
        local name = ((p:type() == "parameter") and field(p, "name"))
        if name then
          out[text_of(name)] = true
        else
        end
      end
    else
    end
    n = n:parent()
  end
  return out
end
local function free_name(taken, name)
  local n = name
  while (taken[n] or primitive_3f(n)) do
    if vim.endswith(n, "\"") then
      n = (n:sub(1, -2) .. "_\"")
    else
      n = (n .. "_")
    end
  end
  taken[n] = true
  return n
end
local function gen_init(node)
  local fields
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, f in ipairs(container_fields(node)) do
      local val_28_
      if not f.default then
        val_28_ = f
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    fields = tbl_26_
  end
  local taken = scope_names(node)
  local alloc_field = allocator_field(fields)
  local gpa
  local and_181_ = not alloc_field
  if and_181_ then
    local any = false
    for _, f in ipairs(fields) do
      any = (any or ((owner(f.type) == "managed") and owner_init(f.type, "") and true))
    end
    and_181_ = any
  end
  gpa = (and_181_ and free_name(taken, "gpa"))
  local names
  do
    local tbl_21_ = {}
    for _, f in ipairs(fields) do
      local k_22_, v_23_
      if not owner_init(f.type, "") then
        k_22_, v_23_ = f.name, free_name(taken, f.name)
      else
        k_22_, v_23_ = nil
      end
      if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
        tbl_21_[k_22_] = v_23_
      else
      end
    end
    names = tbl_21_
  end
  local alloc = (gpa or names[alloc_field])
  local params
  if gpa then
    params = {(gpa .. ": std.mem.Allocator")}
  else
    params = {}
  end
  local inits = {}
  for _, f in ipairs(fields) do
    local case_185_ = owner_init(f.type, alloc)
    if (nil ~= case_185_) then
      local value = case_185_
      table.insert(inits, ("." .. f.name .. " = " .. value))
    else
      local _0 = case_185_
      local name = names[f.name]
      table.insert(params, (name .. ": " .. f.text))
      table.insert(inits, ("." .. f.name .. " = " .. name))
    end
  end
  local body
  if (0 == #inits) then
    body = {"return .{};"}
  elseif (#inits > 3) then
    local tmp_9_ = {"return .{"}
    local function _187_()
      local tbl_26_ = {}
      local i_27_ = 0
      for _, i in ipairs(inits) do
        local val_28_ = ("    " .. i .. ",")
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      return tbl_26_
    end
    vim.list_extend(tmp_9_, _187_())
    table.insert(tmp_9_, "};")
    body = tmp_9_
  else
    body = {("return .{ " .. table.concat(inits, ", ") .. " };")}
  end
  return insert_method(node, method_lines(("init(" .. table.concat(params, ", ") .. ") @This()"), body, true, (line_indent(node:start()) .. "    ")))
end
local function gen_deinit(node)
  local fields = container_fields(node)
  local alloc_field = allocator_field(fields)
  local taken = scope_names(node)
  local gpa = free_name(taken, "gpa")
  local alloc
  if alloc_field then
    alloc = ("self." .. alloc_field)
  else
    alloc = gpa
  end
  local body = {}
  taken["self"] = true
  for i = #fields, 1, -1 do
    local f = fields[i]
    if (f.type and not allocator_3f(f.type)) then
      vim.list_extend(body, free_lines(("self." .. f.name), f.type, alloc, vim.deepcopy(taken)))
    else
    end
  end
  table.insert(body, "self.* = undefined;")
  local uses_gpa
  local and_192_ = not alloc_field
  if and_192_ then
    local any = false
    for _, line in ipairs(body) do
      any = (any or (not line:match("^%s*//") and word_3f(line, gpa)))
    end
    and_192_ = any
  end
  uses_gpa = and_192_
  local _193_
  if uses_gpa then
    _193_ = (", " .. gpa .. ": std.mem.Allocator")
  else
    _193_ = ""
  end
  return insert_method(node, method_lines(("deinit(self: *@This()" .. _193_ .. ") void"), body, true, (line_indent(node:start()) .. "    ")))
end
local function struct_at(node)
  local found = container_at(node)
  if (found and (found:type() == "struct_declaration") and generates_3f(found)) then
    return found
  else
    return nil
  end
end
local function zig_gen_struct(gen)
  local node = struct_at(current_node())
  if node then
    return gen(node)
  else
    return vim.notify("not in a struct", vim.log.levels.WARN)
  end
end
local function struct_actions(node)
  local actions = {}
  if not container_method(node, "init") then
    local function _197_()
      return zig_gen_struct(gen_init)
    end
    table.insert(actions, {title = "Make_Init", action = _197_})
  else
  end
  if not container_method(node, "deinit") then
    local function _199_()
      return zig_gen_struct(gen_deinit)
    end
    table.insert(actions, {title = "Make_Deinit", action = _199_})
  else
  end
  return actions
end
local function method_3f(fn_node)
  local parent = fn_node:parent()
  return (parent and containers[parent:type()] and true)
end
local function zig_self(what)
  local fn_node = current_fn()
  local params = (fn_node and child_of_type(fn_node, "parameters"))
  local self = (params and has_self(params))
  local type = (self and field(self, "type"))
  if (what == "add") then
    local prow, pcol = params:start()
    add_discard(fn_node, "self")
    local _201_
    if (0 == params:named_child_count()) then
      _201_ = ""
    else
      _201_ = ", "
    end
    return insert_text(prow, (pcol + 1), ("self: *@This()" .. _201_))
  elseif (what == "remove") then
    local row, col = field(fn_node, "name"):start()
    return drop_param(row, col, "self", 0)
  elseif (what == "pointer") then
    return replace_node(type, ("*" .. text_of(type)))
  elseif (what == "value") then
    return replace_node(type, pointee(text_of(type)))
  else
    return nil
  end
end
local function used_3f(node, name)
  local found = false
  for child in node:iter_children() do
    local or_204_ = found
    if not or_204_ then
      if ((child:type() == "identifier") and (text_of(child) == name)) then
        local r = child:start()
        or_204_ = not vim.api.nvim_buf_get_lines(0, r, (r + 1), false)[1]:match(("^%s*_ = " .. name .. ";%s*$"))
      else
        or_204_ = used_3f(child, name)
      end
    end
    found = or_204_
  end
  return found
end
local function self_actions(fn_node)
  local self = has_self(child_of_type(fn_node, "parameters"))
  local type = (self and field(self, "type"))
  local actions = {}
  if not self then
    local function _207_()
      return zig_self("add")
    end
    table.insert(actions, {title = "Add_Self", action = _207_})
  else
    if not used_3f(field(fn_node, "body"), "self") then
      local function _208_()
        return zig_self("remove")
      end
      table.insert(actions, {title = "Remove_Self", action = _208_})
    else
    end
    if (type and (text_of(type) ~= "anytype")) then
      local function _212_()
        if pointee(text_of(type)) then
          local function _210_()
            return zig_self("value")
          end
          return {title = "Self_Value", action = _210_}
        else
          local function _211_()
            return zig_self("pointer")
          end
          return {title = "Self_Pointer", action = _211_}
        end
      end
      table.insert(actions, _212_())
    else
    end
  end
  return actions
end
local function self_allocator(fn_node, params)
  local parent = fn_node:parent()
  if (has_self(params) and parent and containers[parent:type()]) then
    local found = nil
    for child in parent:iter_children() do
      local or_215_ = found
      if not or_215_ then
        local type = field(child, "type")
        if ((child:type() == "container_field") and type and allocator_text_3f(text_of(type))) then
          or_215_ = ("self." .. text_of(field(child, "name")))
        else
          or_215_ = nil
        end
      end
      found = or_215_
    end
    return found
  else
    return nil
  end
end
local function local_allocator(decl)
  local dr = decl:start()
  local found = nil
  local n = decl:parent()
  while (n and not found and (n:type() == "block")) do
    for child in n:iter_children() do
      local cr = child:start()
      local local_3f = (child:type() == "variable_declaration")
      local type = (local_3f and field(child, "type"))
      local value = (local_3f and decl_init(child))
      local text = (value and text_of(value))
      local and_219_ = local_3f and (cr < dr)
      if and_219_ then
        if type then
          and_219_ = allocator_text_3f(text_of(type))
        else
          and_219_ = (text and (text:match("allocator$") or text:match("allocator%s*%(%s*%)$")))
        end
      end
      if and_219_ then
        found = text_of(child:named_child(0))
      else
      end
    end
    n = n:parent()
    while (n and (n:type() ~= "block") and (n:type() ~= "function_declaration") and (n:type() ~= "test_declaration")) do
      n = n:parent()
    end
  end
  return found
end
local function fn_allocator(fn_node, decl)
  local params = child_of_type(fn_node, "parameters")
  local param
  local and_222_ = params
  if and_222_ then
    local found = nil
    for p in params:iter_children() do
      local or_223_ = found
      if not or_223_ then
        local type = ((p:type() == "parameter") and field(p, "type"))
        local name = (type and text_of(field(p, "name")))
        if (type and (name ~= "_") and allocator_text_3f(text_of(type))) then
          or_223_ = name
        else
          or_223_ = nil
        end
      end
      found = or_223_
    end
    and_222_ = found
  end
  param = and_222_
  return (param or local_allocator(decl) or (params and self_allocator(fn_node, params)) or ((fn_node:type() == "test_declaration") and "std.testing.allocator"))
end
local function local_decl(node)
  local decl
  if (node and (node:type() == "variable_declaration")) then
    decl = node
  else
    decl = find_ancestor_by_type(node, "variable_declaration")
  end
  local parent = (decl and decl:parent())
  if (parent and (parent:type() == "block")) then
    return decl
  else
    return nil
  end
end
local function deinit_call(decl, fn_node)
  local name = text_of(decl:named_child(0))
  local type = field(decl, "type")
  local value = decl_init(decl)
  local text
  if value then
    text = (text_of(value):gsub("^try%s+", ""))
  else
    text = ""
  end
  local made_by = (text:match("^(.-)%.init%w*%s*%b()$") or text:match("^(.-)%.empty$"))
  local type_text
  local function _229_()
    if type then
      return text_of(type)
    else
      return (made_by or "")
    end
  end
  type_text = resolve(_229_())
  local same_file = (type_text:match("^[%w_%.]+$") and decl_value(type_text))
  local own = deinit_of(type_text)
  local kind = owner(type_text)
  local alloc
  local function _230_()
    return fn_allocator(fn_node, decl)
  end
  alloc = _230_
  if (made_by and (type_text ~= "") and vim.startswith(text_of(decl), "var")) then
    if own then
      local a = alloc()
      local args, missing, needs = deinit_args(own, a)
      if (not missing and (a or not needs)) then
        return (name .. ".deinit(" .. args .. ")")
      else
        return nil
      end
    elseif same_file then
      return nil
    elseif (kind == "managed") then
      return (name .. ".deinit()")
    elseif (kind == "unmanaged") then
      local a = alloc()
      if a then
        return (name .. ".deinit(" .. a .. ")")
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
local function deferred_3f(decl)
  local next = decl:next_named_sibling()
  while (next and (next:type() == "comment")) do
    next = next:next_named_sibling()
  end
  local name = text_of(decl:named_child(0))
  return (next and vim.startswith((text_of(next):gsub("^err", "")), ("defer " .. name .. ".deinit(")) and true)
end
local function scope_at(node)
  if (node and (node:type() == "function_declaration")) then
    return node
  else
    return (find_ancestor_by_type(node, "function_declaration") or find_ancestor_by_type(node, "test_declaration"))
  end
end
local function zig_add_defer(keyword)
  local fn_node = scope_at(current_node())
  local decl = local_decl(current_node())
  local call = (decl and deinit_call(decl, fn_node))
  local sr = decl:start()
  local er = decl:end_()
  return vim.api.nvim_buf_set_lines(0, (er + 1), (er + 1), false, {(line_indent(sr) .. keyword .. " " .. call .. ";")})
end
local function defer_actions(fn_node, node)
  local decl = local_decl(node)
  if (decl and deinit_call(decl, fn_node) and not deferred_3f(decl)) then
    local function _236_()
      return zig_add_defer("defer")
    end
    local function _237_()
      return zig_add_defer("errdefer")
    end
    return {{title = "Add_Defer", action = _236_}, {title = "Add_Errdefer", action = _237_}}
  else
    return {}
  end
end
local function switch_at(node)
  if (node and (node:type() == "switch_expression")) then
    return node
  else
    return find_ancestor_by_type(node, "switch_expression")
  end
end
local function switch_operand(switch)
  local open = false
  local found = nil
  for child in switch:iter_children() do
    local or_240_ = found
    if not or_240_ then
      if (child:type() == "(") then
        open = true
        or_240_ = nil
      elseif (open and child:named()) then
        or_240_ = child
      else
        or_240_ = nil
      end
    end
    found = or_240_
  end
  return found
end
local function this_container(node)
  local n = node
  while (n and not containers[n:type()] and (n:type() ~= "source_file")) do
    n = n:parent()
  end
  return n
end
local function lexical_decl(node, name, before)
  local br
  if before then
    br = before:start()
  else
    br = math.huge
  end
  local n = node
  local found = nil
  while (n and not found) do
    for child in n:iter_children() do
      if ((child:type() == "variable_declaration") and (text_of(child:named_child(0)) == name) and ((n:type() ~= "block") or (child:start() < br))) then
        found = child
      else
      end
    end
    n = n:parent()
  end
  return found
end
local function this_3f(value)
  return (value and (text_of(value) == "@This()"))
end
local function lookup_type(type, scope, depth)
  local bare = (pointee(type) or type):gsub("^%?", "")
  local parts = vim.split(bare, ".", {plain = true})
  if bare:find("@This()", 1, true) then
    return this_container(scope)
  elseif (((depth or 0) > 4) or not bare:match("^[%w_%.]+$")) then
    return nil
  else
    local function follow(decl)
      local value = (decl and decl_init(decl))
      if not value then
        return nil
      elseif this_3f(value) then
        return this_container(decl:parent())
      elseif containers[value:type()] then
        return value
      elseif ((value:type() == "identifier") or (value:type() == "field_expression")) then
        return lookup_type(text_of(value), decl:parent(), ((depth or 0) + 1))
      else
        return nil
      end
    end
    local found = follow(lexical_decl(scope, parts[1]))
    for i = 2, #parts do
      if not found then break end
      local function _245_()
        local hit = nil
        for child in found:iter_children() do
          local or_246_ = hit
          if not or_246_ then
            if ((child:type() == "variable_declaration") and (text_of(child:named_child(0)) == parts[i])) then
              or_246_ = child
            else
              or_246_ = nil
            end
          end
          hit = or_246_
        end
        return hit
      end
      found = follow(_245_())
    end
    return found
  end
end
local function local_type(fn_node, name, at)
  local params = child_of_type(fn_node, "parameters")
  local i = (params and param_index(params, name))
  local decl = (not i and lexical_decl(at:parent(), name, at))
  local mine = (decl and vim.treesitter.is_ancestor(fn_node, decl))
  local type
  if i then
    type = field(params:named_child(i), "type")
  elseif mine then
    type = field(decl, "type")
  else
    type = nil
  end
  return (type and text_of(type))
end
local function type_container(type, scope)
  local value
  local or_250_ = lookup_type(type, scope)
  if not or_250_ then
    local bare = (pointee(type) or type):gsub("^%?", "")
    or_250_ = (bare:match("^[%w_%.]+$") and decl_value(resolve(bare)))
  end
  value = or_250_
  return (value and (containers[value:type()] or (value:type() == "source_file")) and value)
end
local function operand_container(fn_node, operand)
  local parts = vim.split((text_of(operand):gsub("%.%*$", "")), ".", {plain = true})
  local head = local_type(fn_node, parts[1], operand)
  local type = head
  local found = (head and type_container(head, fn_node))
  for i = 2, #parts do
    if not found then break end
    local f
    do
      local hit = nil
      for _, f0 in ipairs(container_fields(found)) do
        local or_252_ = hit
        if not or_252_ then
          if (f0.name == parts[i]) then
            or_252_ = f0
          else
            or_252_ = nil
          end
        end
        hit = or_252_
      end
      f = hit
    end
    type = (f and f.text)
    found = (f and f.text and type_container(f.text, found))
  end
  return found, type
end
local function plain_type_3f(type)
  local bare = (pointee(type) or type):gsub("^%?", "")
  return (primitive_3f(bare) or bare:match("^%[") or bare:match("^error[{.]") or (bare == "anyerror"))
end
local function switch_tags(switch)
  local tags = {}
  local other = false
  for prong in switch:iter_children() do
    if (prong:type() == "switch_case") then
      if text_of(prong):match("^[%w%s]*else%s*=>") then
        other = true
      elseif text_of(prong):match("^_%s*=>") then
        other = true
      else
        for item in prong:iter_children() do
          if (item:type() == "=>") then break end
          if (item:type() == "field_expression") then
            tags[text_of(field(item, "member"))] = true
          else
          end
        end
      end
    else
    end
  end
  return tags, other
end
local function missing_tags(switch, container)
  local kind = containers[container:type()]
  local tags = switch_tags(switch)
  if ((kind == "enum") or ((kind == "union") and not untagged_3f(kind, container))) then
    local tbl_26_ = {}
    local i_27_ = 0
    for _, f in ipairs(container_fields(container)) do
      local val_28_
      if not tags[f.name] then
        val_28_ = f
      else
        val_28_ = nil
      end
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    return tbl_26_
  else
    return nil
  end
end
local function type_definition(client, row, col)
  local line = vim.api.nvim_buf_get_lines(0, row, (row + 1), false)[1]
  local req = {textDocument = vim.lsp.util.make_text_document_params(0), position = {line = row, character = vim.str_utfindex(line, client.offset_encoding, col, false)}}
  local ask
  local function _260_()
    local res = client:request_sync("textDocument/typeDefinition", req, 2000, 0)
    local case_261_ = (res and res.result)
    if ((_G.type(case_261_) == "table") and (nil ~= case_261_.uri)) then
      local uri = case_261_.uri
      local one = case_261_
      return one
    elseif (nil ~= case_261_) then
      local list = case_261_
      return list[1]
    else
      return nil
    end
  end
  ask = _260_
  local loc = nil
  for i = 1, 3 do
    if loc then break end
    if (i > 1) then
      vim.wait(200)
    else
    end
    loc = ask()
  end
  return loc
end
local function zls_container(operand)
  local row, col = operand:end_()
  local client = vim.lsp.get_clients({bufnr = 0, name = "zls"})[1]
  local loc = (client and type_definition(client, row, (col - 1)))
  local target = (loc and (loc.targetSelectionRange or loc.range))
  if (target and ((loc.targetUri or loc.uri) == vim.uri_from_bufnr(0))) then
    local r = target.start.line
    local text = vim.api.nvim_buf_get_lines(0, r, (r + 1), false)[1]
    local c = vim.str_byteindex(text, client.offset_encoding, target.start.character, false)
    local parser = vim.treesitter.get_parser(0, "zig")
    local at = parser:named_node_for_range({r, c, r, c})
    local decl = (at and at:parent())
    local node = container_at(at)
    if (decl and (decl:type() == "variable_declaration") and this_3f(decl_init(decl))) then
      return this_container(decl:parent())
    elseif node then
      local nr, nc = node:start()
      if ((nr == r) and (nc == c)) then
        return node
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
local function value_switch_3f(node)
  local parent = node:parent()
  local t = (parent and parent:type())
  if ((t == "block") or (t == "if_statement") or (t == "for_statement") or (t == "while_statement") or (t == "labeled_statement") or (t == "expression_statement") or (t == "defer_statement") or (t == "errdefer_statement")) then
    return false
  elseif (t == "switch_case") then
    return value_switch_3f(parent:parent())
  else
    return true
  end
end
local function capture_name(switch, fn_node)
  local taken = scope_names(switch)
  local function walk(node)
    for child, name in node:iter_children() do
      if (name == "member") then
      elseif (child:type() == "identifier") then
        taken[text_of(child)] = true
      else
        walk(child)
      end
    end
    return nil
  end
  walk(fn_node)
  local found = nil
  for _, n in ipairs({"v", "payload", "v2", "v3", "v4", "v5"}) do
    local or_269_ = found
    if not or_269_ then
      if not taken[n] then
        or_269_ = n
      else
        or_269_ = nil
      end
    end
    found = or_269_
  end
  return found
end
local function prong_lines(f, value_3f, capture)
  local tag = ("." .. f.name .. " => ")
  if value_3f then
    return {(tag .. "@panic(\"todo\"),")}
  elseif no_value_3f(f) then
    return {(tag .. "{},")}
  else
    return {(tag .. "|" .. capture .. "| {"), ("    _ = " .. capture .. ";"), "},"}
  end
end
local function zig_fill_switch()
  local fn_node = scope_at(current_node())
  local switch = switch_at(current_node())
  local operand = (switch and switch_operand(switch))
  local container = (operand and (operand_container(fn_node, operand) or zls_container(operand)))
  local missing = (container and missing_tags(switch, container))
  if not switch then
    return vim.notify("not in a switch", vim.log.levels.WARN)
  elseif not container then
    return vim.notify(("no union or enum in this file for " .. text_of(operand)), vim.log.levels.WARN)
  elseif not missing then
    return vim.notify("not a tagged union or enum", vim.log.levels.WARN)
  elseif (0 == #missing) then
    return vim.notify("no tags missing")
  else
    local open = child_of_type(switch, "{")
    local close = switch:child((switch:child_count() - 1))
    local last = close:prev_sibling()
    local cases
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for c in switch:iter_children() do
        local val_28_
        if (c:type() == "switch_case") then
          val_28_ = c
        else
          val_28_ = nil
        end
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      cases = tbl_26_
    end
    local last_case = cases[#cases]
    local indent = (line_indent(switch:start()) .. "    ")
    local value_3f = value_switch_3f(switch)
    local capture = capture_name(switch, fn_node)
    local lines = {}
    local or_, oc = open:end_()
    local er, ec = last:end_()
    local cr, cc = close:start()
    for _, f in ipairs(missing) do
      for _0, line in ipairs(prong_lines(f, value_3f, capture)) do
        table.insert(lines, (indent .. line))
      end
    end
    if nonexhaustive_3f(container) then
      local _274_
      if value_3f then
        _274_ = "@panic(\"todo\"),"
      else
        _274_ = "{},"
      end
      table.insert(lines, (indent .. "_ => " .. _274_))
    else
    end
    if (or_ == cr) then
      local old
      do
        local tbl_26_ = {}
        local i_27_ = 0
        for _, c in ipairs(cases) do
          local val_28_ = (indent .. text_of(c) .. ",")
          if (nil ~= val_28_) then
            i_27_ = (i_27_ + 1)
            tbl_26_[i_27_] = val_28_
          else
          end
        end
        old = tbl_26_
      end
      return vim.api.nvim_buf_set_text(0, or_, oc, cr, cc, vim.split(("\n" .. table.concat(vim.list_extend(old, lines), "\n") .. "\n" .. indent:sub(5)), "\n"))
    else
      vim.api.nvim_buf_set_text(0, er, ec, cr, cc, vim.split(("\n" .. table.concat(lines, "\n") .. "\n" .. indent:sub(5)), "\n"))
      if (last_case and (last_case:next_sibling():type() ~= ",")) then
        local lr, lc = last_case:end_()
        return insert_text(lr, lc, ",")
      else
        return nil
      end
    end
  end
end
local function switch_actions(fn_node, node)
  local switch = switch_at(node)
  local operand = (switch and switch_operand(switch))
  local _, other
  if switch then
    _, other = switch_tags(switch)
  else
    _, other = nil, true
  end
  local container, type
  if (not other and operand) then
    container, type = operand_container(fn_node, operand)
  else
    container, type = nil
  end
  local missing = (container and missing_tags(switch, container))
  if (not other and operand and (operand:type() ~= "call_expression") and not (type and not container and plain_type_3f(type)) and (not container or (missing and (0 < #missing)))) then
    return {{title = "Fill_Switch", action = zig_fill_switch}}
  else
    return {}
  end
end
local null_ls = require("null-ls")
local function node_at(params)
  local parser = vim.treesitter.get_parser(params.bufnr, "zig", {error = false})
  local r, c = (params.row - 1), params.col
  if parser then
    parser:parse()
    return parser:named_node_for_range({r, c, r, c})
  else
    return nil
  end
end
local function fn_at(node)
  if (node and (node:type() == "function_declaration")) then
    return node
  else
    return find_ancestor_by_type(node, "function_declaration")
  end
end
local param_actions = {{"Io", "io", "std.Io"}, {"Allocator", "gpa", "std.mem.Allocator"}, {"Ctx", "ctx", "Context"}}
local function fn_actions(fn_node, node)
  local params = child_of_type(fn_node, "parameters")
  local call = call_at(node)
  local actions
  if generated_set(fn_node) then
    actions = {{title = "Update_Errors", action = zig_gen_errs}, {title = "Remove_Errors", action = zig_remove_errs}}
  else
    actions = {{title = "Add_Errors", action = zig_gen_errs}}
  end
  if call then
    local _287_
    if tried_3f(call) then
      _287_ = "Remove_Try"
    else
      _287_ = "Add_Try"
    end
    table.insert(actions, {title = _287_, action = zig_toggle_try})
  else
  end
  for _, _290_ in ipairs(param_actions) do
    local label = _290_[1]
    local name = _290_[2]
    local type = _290_[3]
    local _291_
    if param_index(params, name) then
      _291_ = "Remove_"
    else
      _291_ = "Add_"
    end
    local function _293_()
      return zig_toggle_param(name, type)
    end
    table.insert(actions, {title = (_291_ .. label), action = _293_})
  end
  if method_3f(fn_node) then
    vim.list_extend(actions, self_actions(fn_node))
  else
  end
  vim.list_extend(actions, defer_actions(fn_node, node))
  return vim.list_extend(actions, switch_actions(fn_node, node))
end
local function method_actions(container)
  local actions = {}
  for _, _295_ in ipairs({{"format", "Format"}, {"jsonStringify", "JsonStringify"}}) do
    local method = _295_[1]
    local label = _295_[2]
    local _296_
    if container_method(container, method) then
      _296_ = "Update_"
    else
      _296_ = "Make_"
    end
    local function _298_()
      return zig_gen_method(method)
    end
    table.insert(actions, {title = (_296_ .. label), action = _298_})
    if (#cascade(container, method) > 1) then
      local function _299_()
        return zig_cascade_method(method)
      end
      table.insert(actions, {title = ("Cascade_" .. label), action = _299_})
    else
    end
  end
  return actions
end
local function decl_3f(node)
  return ((node:type() == "function_declaration") or (node:type() == "variable_declaration"))
end
local function member_decl_3f(node)
  local parent = node:parent()
  return (decl_3f(node) and parent and ((parent:type() == "source_file") or containers[parent:type()]) and true)
end
local function decl_name(decl)
  if (decl:type() == "function_declaration") then
    return field(decl, "name")
  else
    return decl:named_child(0)
  end
end
local function pub_3f(decl, src)
  return vim.startswith(vim.treesitter.get_node_text(decl, (src or 0)), "pub ")
end
local function pub_decl_at(node)
  local n = node
  local found = nil
  while (n and not found) do
    if member_decl_3f(n) then
      found = n
    elseif ((n ~= node) and containers[n:type()]) then
      n = nil
    else
      n = n:parent()
    end
  end
  return found
end
local function private_decls(container, src)
  local out = {}
  local function walk(node)
    for child in node:iter_children() do
      if decl_3f(child) then
        if not pub_3f(child, src) then
          table.insert(out, child)
        else
        end
        local value = decl_init(child)
        if (value and containers[value:type()]) then
          walk(value)
        else
        end
      else
      end
    end
    return nil
  end
  walk(container)
  return out
end
local function add_pubs(buf, decls)
  local starts
  do
    local tbl_26_ = {}
    local i_27_ = 0
    for _, d in ipairs(decls) do
      local val_28_ = {d:start()}
      if (nil ~= val_28_) then
        i_27_ = (i_27_ + 1)
        tbl_26_[i_27_] = val_28_
      else
      end
    end
    starts = tbl_26_
  end
  local function _307_(a, b)
    return ((a[1] > b[1]) or ((a[1] == b[1]) and (a[2] > b[2])))
  end
  table.sort(starts, _307_)
  for _, _308_ in ipairs(starts) do
    local r = _308_[1]
    local c = _308_[2]
    vim.api.nvim_buf_set_text(buf, r, c, r, c, {"pub "})
  end
  return nil
end
local function references(decl, retry)
  local name = decl_name(decl)
  local row, col = name:start()
  local line = vim.api.nvim_buf_get_lines(0, row, (row + 1), false)[1]
  local uri = vim.uri_from_bufnr(0)
  local found = {}
  for _, client in ipairs(vim.lsp.get_clients({bufnr = 0, name = "zls"})) do
    local req = {textDocument = vim.lsp.util.make_text_document_params(0), position = {line = row, character = vim.str_utfindex(line, client.offset_encoding, col, false)}, context = {includeDeclaration = false}}
    local ask
    local function _309_()
      local res = client:request_sync("textDocument/references", req, 2000, 0)
      return ((res and res.result) or {})
    end
    ask = _309_
    local first = ask()
    local refs
    local and_310_ = retry
    if and_310_ then
      local function _311_(_241)
        return (_241.uri == uri)
      end
      and_310_ = vim.iter(first):all(_311_)
    end
    if and_310_ then
      vim.wait(300)
      refs = ask()
    else
      refs = first
    end
    for _0, loc in ipairs(refs) do
      table.insert(found, {uri = loc.uri, line = loc.range.start.line})
    end
  end
  return found
end
local function project_files(file)
  local root = (vim.fs.root(file, "build.zig") or vim.fs.dirname(file))
  local skip
  local function _313_(_241)
    local base = vim.fs.basename(_241)
    return not ((base == ".zig-cache") or (base == "zig-out") or vim.startswith(base, "."))
  end
  skip = _313_
  local tbl_26_ = {}
  local i_27_ = 0
  for name, kind in vim.fs.dir(root, {depth = 20, skip = skip}) do
    local val_28_
    do
      local path = vim.fs.joinpath(root, name)
      if ((kind == "file") and vim.endswith(name, ".zig") and (path ~= file)) then
        val_28_ = path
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
  return tbl_26_
end
local function member_names_of(node, src, out)
  for child, fname in node:iter_children() do
    if (fname == "member") then
      out[vim.treesitter.get_node_text(child, src)] = true
    else
      member_names_of(child, src, out)
    end
  end
  return out
end
local function used_outside(file)
  local file0 = vim.fs.normalize(file)
  local out = {}
  for _, path in ipairs(project_files(file0)) do
    local fd = io.open(path)
    local text = (fd and fd:read("*a"))
    if fd then
      fd:close()
    else
    end
    local and_318_ = text
    if and_318_ then
      local hit = false
      for rel in text:gmatch("@import%s*%(%s*\"([^\"]+)\"") do
        hit = (hit or (file0 == vim.fs.normalize(vim.fs.joinpath(vim.fs.dirname(path), rel))))
      end
      and_318_ = hit
    end
    if and_318_ then
      local root = vim.treesitter.get_string_parser(text, "zig"):parse()[1]:root()
      for name in pairs(member_names_of(root, text, {})) do
        if not out[name] then
          out[name] = path
        else
        end
      end
    else
    end
  end
  return out
end
local function zig_add_pub()
  local decl = pub_decl_at(current_node())
  if decl then
    return add_pubs(0, {decl})
  else
    return nil
  end
end
local std_hooks = {format = true, jsonStringify = true, jsonParse = true, main = true, std_options = true, panic = true}
local function zig_remove_pub()
  local decl = pub_decl_at(current_node())
  local name = (decl and text_of(decl_name(decl)))
  local uri = vim.uri_from_bufnr(0)
  local ref
  local and_322_ = decl and not std_hooks[name]
  if and_322_ then
    local function _323_(_241)
      return (_241.uri ~= uri)
    end
    and_322_ = vim.iter(references(decl, true)):find(_323_)
  end
  ref = and_322_
  local outside
  local function _324_()
    return used_outside(vim.api.nvim_buf_get_name(0))[name]
  end
  outside = _324_
  local other
  if ref then
    other = vim.uri_to_fname(ref.uri)
  elseif (decl and not std_hooks[name]) then
    other = outside()
  else
    other = nil
  end
  if decl then
    if std_hooks[name] then
      return vim.notify(("std looks " .. name .. " up by name, left pub"), vim.log.levels.WARN)
    elseif other then
      return vim.notify((name .. " is used in " .. vim.fs.basename(other) .. ", left pub"), vim.log.levels.WARN)
    else
      local r, c = decl:start()
      local len = #text_of(decl):match("^pub%s+")
      return vim.api.nvim_buf_set_text(0, r, c, r, (c + len), {""})
    end
  else
    return nil
  end
end
local function zig_pub_needed()
  local container = container_at(current_node())
  local used = used_outside(vim.api.nvim_buf_get_name(0))
  local parent = container:parent()
  local own = ((parent:type() == "variable_declaration") and not pub_3f(parent) and parent)
  local needed
  if (own and used[text_of(decl_name(own))]) then
    needed = {own}
  else
    needed = {}
  end
  for _, decl in ipairs(private_decls(container)) do
    if used[text_of(decl_name(decl))] then
      table.insert(needed, decl)
    else
    end
  end
  add_pubs(0, needed)
  return vim.notify(("made " .. #needed .. " pub"))
end
local function movable_struct(node)
  local n = node
  while (n and n:parent() and (n:parent():type() ~= "source_file")) do
    n = n:parent()
  end
  local value = (n and n:parent() and (n:type() == "variable_declaration") and decl_init(n))
  if (value and (value:type() == "struct_declaration") and vim.startswith(text_of(value), "struct")) then
    return n
  else
    return nil
  end
end
local function names_used(node, src, out)
  for child, fname in node:iter_children() do
    if (child:type() == "identifier") then
      if not ((fname == "member") or (fname == "name") or ((node:type() == "variable_declaration") and child:equal(node:named_child(0)))) then
        out[vim.treesitter.get_node_text(child, src)] = true
      else
      end
    else
      names_used(child, src, out)
    end
  end
  return out
end
local function first_name(node, src)
  local case_333_ = (node and node:type())
  if (case_333_ == "identifier") then
    return vim.treesitter.get_node_text(node, src)
  elseif (case_333_ == "field_expression") then
    return first_name(field(node, "object"), src)
  elseif (case_333_ == "call_expression") then
    return first_name(field(node, "function"), src)
  else
    return nil
  end
end
local function member_names(node, src, skip, out)
  for child, fname in node:iter_children() do
    if (fname == "member") then
      if not skip[first_name(field(node, "object"), src)] then
        out[vim.treesitter.get_node_text(child, src)] = true
      else
      end
    else
      member_names(child, src, skip, out)
    end
  end
  return out
end
local function top_decls(root)
  local tbl_21_ = {}
  for child in root:iter_children() do
    local k_22_, v_23_
    if member_decl_3f(child) then
      k_22_, v_23_ = text_of(decl_name(child)), child
    else
      k_22_, v_23_ = nil
    end
    if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
      tbl_21_[k_22_] = v_23_
    else
    end
  end
  return tbl_21_
end
local function import_3f(decl, decls)
  local value = decl_init(decl)
  local text = (value and text_of(value))
  if not value then
    return false
  elseif text:match("^@import%(") then
    return true
  elseif (not text:find("@This", 1, true) and ((value:type() == "identifier") or (value:type() == "field_expression") or (value:type() == "call_expression"))) then
    local ok = true
    for n in pairs(names_used(value, 0, {})) do
      ok = (ok and decls[n] and import_3f(decls[n], decls))
    end
    return ok
  else
    return false
  end
end
local function needed_decls(body, decls, name, own)
  local copy = {}
  local import = {}
  local function need(names)
    for n in pairs(names) do
      local d = decls[n]
      if (d and (n ~= name) and not copy[n] and not import[n]) then
        if import_3f(d, decls) then
          copy[n] = true
          need(names_used(decl_init(d), 0, {}))
        else
          import[n] = true
        end
      else
      end
    end
    return nil
  end
  local function _342_()
    local tbl_21_ = {}
    for n in pairs(names_used(body, 0, {})) do
      local k_22_, v_23_
      local _344_
      do
        local t_343_ = own
        if (nil ~= t_343_) then
          t_343_ = t_343_[n]
        else
        end
        if (nil ~= t_343_) then
          t_343_ = t_343_.decl
        else
        end
        _344_ = t_343_
      end
      if not _344_ then
        k_22_, v_23_ = n, true
      else
        k_22_, v_23_ = nil
      end
      if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
        tbl_21_[k_22_] = v_23_
      else
      end
    end
    return tbl_21_
  end
  need(_342_())
  return copy, import
end
local function own_names(value)
  local tbl_21_ = {}
  for child in value:iter_children() do
    local k_22_, v_23_
    do
      local name
      if (child:type() == "container_field") then
        name = field(child, "name")
      elseif decl_3f(child) then
        name = decl_name(child)
      else
        name = nil
      end
      if name then
        k_22_, v_23_ = text_of(name), {decl = decl_3f(child)}
      else
        k_22_, v_23_ = nil
      end
    end
    if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
      tbl_21_[k_22_] = v_23_
    else
    end
  end
  return tbl_21_
end
local function doc_rows(decl)
  local rows = {}
  local dr = decl:start()
  local prev = decl:prev_sibling()
  local row = dr
  while (prev and (prev:type() == "comment") and vim.startswith(text_of(prev), "///") and ((prev:start() + 1) == row)) do
    row = prev:start()
    table.insert(rows, 1, row)
    prev = prev:prev_sibling()
  end
  return rows
end
local function body_lines(value)
  local open = child_of_type(value, "{")
  local close
  do
    local last = nil
    for child in value:iter_children() do
      if (child:type() == "}") then
        last = child
      else
        last = last
      end
    end
    close = last
  end
  local _, _0, ob = open:end_()
  local _1, _2, cb = close:start()
  local lines = vim.split(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n"):sub((ob + 1), cb), "\n")
  local indent = (line_indent(value:start()) .. "    ")
  if ((#lines > 0) and (vim.trim(lines[1]) == "")) then
    table.remove(lines, 1)
  else
  end
  if ((#lines > 0) and (vim.trim(lines[#lines]) == "")) then
    table.remove(lines)
  else
  end
  local tbl_26_ = {}
  local i_27_ = 0
  for _3, line in ipairs(lines) do
    local val_28_
    if vim.startswith(line, indent) then
      val_28_ = line:sub((#indent + 1))
    else
      val_28_ = vim.trim(line)
    end
    if (nil ~= val_28_) then
      i_27_ = (i_27_ + 1)
      tbl_26_[i_27_] = val_28_
    else
    end
  end
  return tbl_26_
end
local function unmovable(name, copy, import, decls, own)
  local why = nil
  for _, names in ipairs({copy, import}) do
    local or_357_ = why
    if not or_357_ then
      local w = nil
      for n in pairs(names) do
        local or_358_ = w
        if not or_358_ then
          if child_of_type(decls[n], "var") then
            or_358_ = (name .. " uses the var " .. n .. " of this file, left as it is")
          elseif own[n] then
            or_358_ = (n .. " is a name of this file and of " .. name .. ", left as it is")
          else
            or_358_ = nil
          end
        end
        w = or_358_
      end
      or_357_ = w
    end
    why = or_357_
  end
  return why
end
local function zig_move_to_file()
  local decl = movable_struct(current_node())
  local name = text_of(decl_name(decl))
  local file = vim.api.nvim_buf_get_name(0)
  local path = vim.fs.joinpath(vim.fs.dirname(file), (name .. ".zig"))
  local root = decl:parent()
  local own = own_names(decl_init(decl))
  local all = top_decls(root)
  local copy, import = needed_decls(decl_init(decl), all, name, own)
  local why = unmovable(name, copy, import, all, own)
  if vim.uv.fs_stat(path) then
    return vim.notify((path .. " already exists"), vim.log.levels.WARN)
  elseif why then
    return vim.notify(why, vim.log.levels.WARN)
  else
    local docs
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for _, r in ipairs(doc_rows(decl)) do
        local val_28_ = (vim.api.nvim_buf_get_lines(0, r, (r + 1), false)[1]:gsub("^%s*///", "//!"))
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      docs = tbl_26_
    end
    local doc_start = doc_rows(decl)[1]
    local head
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for child in root:iter_children() do
        local val_28_
        do
          local n = (member_decl_3f(child) and text_of(decl_name(child)))
          if copy[n] then
            val_28_ = (text_of(child):gsub("^pub%s+", ""))
          elseif import[n] then
            val_28_ = ("const " .. n .. " = @import(\"" .. vim.fs.basename(file) .. "\")." .. n .. ";")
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
      head = tbl_26_
    end
    local lines = vim.split(table.concat({("const " .. name .. " = @This();"), unpack(head)}, "\n"), "\n")
    local _
    if (#head > 0) then
      _ = table.insert(lines, 2, "")
    else
      _ = nil
    end
    local start = (#lines + 1)
    local _0 = table.insert(lines, "")
    local _1 = vim.list_extend(lines, body_lines(decl_init(decl)))
    local text = table.concat(lines, "\n")
    local new_root = vim.treesitter.get_string_parser(text, "zig"):parse()[1]:root()
    local _364_
    if pub_3f(decl) then
      _364_ = "pub "
    else
      _364_ = ""
    end
    replace_node(decl, (_364_ .. "const " .. name .. " = @import(\"" .. name .. ".zig\");"))
    local parser = vim.treesitter.get_parser(0, "zig")
    local old_root = parser:parse()[1]:root()
    local decls = top_decls(old_root)
    local imports
    do
      local tbl_21_ = {}
      for n, d in pairs(decls) do
        local k_22_, v_23_
        if ((n ~= name) and import_3f(d, decls)) then
          k_22_, v_23_ = n, true
        else
          k_22_, v_23_ = nil
        end
        if ((k_22_ ~= nil) and (v_23_ ~= nil)) then
          tbl_21_[k_22_] = v_23_
        else
        end
      end
      imports = tbl_21_
    end
    local used_here = member_names(old_root, 0, imports, {})
    local used_there = member_names(new_root, text, copy, {})
    local new_pubs
    do
      local tbl_26_ = {}
      local i_27_ = 0
      for _2, d in ipairs(private_decls(new_root, text)) do
        local val_28_
        if ((d:start() >= start) and used_here[vim.treesitter.get_node_text(decl_name(d), text)]) then
          val_28_ = d
        else
          val_28_ = nil
        end
        if (nil ~= val_28_) then
          i_27_ = (i_27_ + 1)
          tbl_26_[i_27_] = val_28_
        else
        end
      end
      new_pubs = tbl_26_
    end
    local old_pubs = {}
    for n in pairs(import) do
      if not pub_3f(decls[n]) then
        table.insert(old_pubs, decls[n])
      else
      end
    end
    for n, d in pairs(decls) do
      local value = decl_init(d)
      if ((n ~= name) and value and containers[value:type()]) then
        for _2, inner in ipairs(private_decls(value)) do
          if used_there[text_of(decl_name(inner))] then
            table.insert(old_pubs, inner)
          else
          end
        end
      else
      end
    end
    add_pubs(0, old_pubs)
    if doc_start then
      vim.api.nvim_buf_set_lines(0, doc_start, (doc_start + #docs), false, {})
    else
    end
    local function _374_(_241, _242)
      return (_241:start() > _242:start())
    end
    table.sort(new_pubs, _374_)
    for _2, d in ipairs(new_pubs) do
      local r, c = d:start()
      local line = lines[(r + 1)]
      lines[(r + 1)] = (line:sub(1, c) .. "pub " .. line:sub((c + 1)))
    end
    local _375_
    if (0 == #docs) then
      _375_ = lines
    else
      table.insert(docs, "")
      vim.list_extend(docs, lines)
      _375_ = docs
    end
    vim.fn.writefile(_375_, path)
    local function _377_()
      return vim.system({"zig", "fmt", path}):wait()
    end
    pcall(_377_)
    vim.cmd("silent update")
    return vim.notify(("moved " .. name .. " to " .. name .. ".zig, " .. (#old_pubs + #new_pubs) .. " made pub"))
  end
end
local function pub_actions(node, container)
  local decl = pub_decl_at(node)
  local actions = {}
  if decl then
    local function _379_()
      if pub_3f(decl) then
        return {title = "Remove_Pub", action = zig_remove_pub}
      else
        return {title = "Add_Pub", action = zig_add_pub}
      end
    end
    table.insert(actions, _379_())
  else
  end
  if (container and (#private_decls(container) > 0)) then
    table.insert(actions, {title = "Pub_Needed", action = zig_pub_needed})
  else
  end
  if (node and movable_struct(node)) then
    table.insert(actions, {title = "Move_To_File", action = zig_move_to_file})
  else
  end
  return actions
end
local function zig_actions(params)
  local node = node_at(params)
  local fn_node = fn_at(node)
  local container = container_at(node)
  local toggles
  local _383_
  if vim.g.zig_fix_all then
    _383_ = ": On"
  else
    _383_ = ": Off"
  end
  local function _385_()
    return zig_toggle("zig_fix_all", "fix all")
  end
  local _386_
  if vim.g.zig_organise_imports then
    _386_ = ": On"
  else
    _386_ = ": Off"
  end
  local function _388_()
    return zig_toggle("zig_organise_imports", "organise imports")
  end
  toggles = {{title = ("Toggle_FixAll" .. _383_), action = _385_}, {title = ("Toggle_OrganiseImports" .. _386_), action = _388_}}
  local test = (not fn_node and find_ancestor_by_type(node, "test_declaration"))
  local actions
  if (fn_node and field(fn_node, "body")) then
    actions = fn_actions(fn_node, node)
  elseif test then
    local tmp_9_ = defer_actions(test, node)
    vim.list_extend(tmp_9_, switch_actions(test, node))
    actions = tmp_9_
  else
    actions = {}
  end
  if (container and generates_3f(container)) then
    vim.list_extend(actions, method_actions(container))
    if (container:type() == "struct_declaration") then
      vim.list_extend(actions, struct_actions(container))
    else
    end
  else
  end
  vim.list_extend(actions, pub_actions(node, container))
  return vim.list_extend(actions, toggles)
end
if not null_ls.is_registered("zig-actions_no_show") then
  null_ls.register({name = "zig-actions_no_show", method = {null_ls.methods.CODE_ACTION}, filetypes = {"zig"}, generator = {fn = zig_actions}})
else
end
local group = vim.api.nvim_create_augroup("zig_on_save", {clear = false})
vim.api.nvim_clear_autocmds({group = group, buffer = 0})
local function apply_source_action(buf, kind)
  for _, client in ipairs(vim.lsp.get_clients({bufnr = buf, name = "zls"})) do
    local params = {textDocument = vim.lsp.util.make_text_document_params(buf), range = {start = {line = 0, character = 0}, ["end"] = {line = vim.api.nvim_buf_line_count(buf), character = 0}}, context = {only = {kind}, diagnostics = {}}}
    local res = client:request_sync("textDocument/codeAction", params, 1000, buf)
    for _0, action in ipairs(((res and res.result) or {})) do
      if action.edit then
        vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
      else
      end
    end
  end
  return nil
end
local function _394_(args)
  if vim.g.zig_organise_imports then
    apply_source_action(args.buf, "source.organizeImports")
  else
  end
  if vim.g.zig_fix_all then
    return apply_source_action(args.buf, "source.fixAll")
  else
    return nil
  end
end
vim.api.nvim_create_autocmd("BufWritePre", {group = group, buffer = 0, callback = _394_})
vim.bo.errorformat = table.concat({"%f:%l:%c: %trror: %m", "%f:%l:%c: %tote: %m", "%+Gerror: '%.%#' failed:", "%+Gthread %.%# panic: %.%#", "%-G%\\s%#%.%#/lib/zig/%.%#", "%\\s%#%f:%l:%c: 0x%*[0-9a-f] in %m", "%-G%.%#"}, ",")
vim.b.test_cmd = "zig build test"
vim.b.test_filter = "-Dtest-filter="
local function build_file()
  return vim.fs.find("build.zig", {upward = true, path = vim.fn.getcwd()})[1]
end
local function script_3f(buf)
  local first = vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  return (first and vim.startswith(first, "//usr/bin/env ") and true)
end
local function set_build_cmds(buf)
  local file = vim.fn.shellescape(vim.api.nvim_buf_get_name(buf), 1)
  if script_3f(buf) then
    vim.bo[buf]["makeprg"] = ("sh " .. file)
    vim.b[buf]["build_cmd"] = nil
    vim.b[buf]["run_cmd"] = ("sh " .. file)
    return nil
  elseif build_file() then
    vim.bo[buf]["makeprg"] = "zig build $*"
    vim.b[buf]["build_cmd"] = "zig build"
    vim.b[buf]["run_cmd"] = "zig build run -freference-trace=10 -j$(nproc)"
    return nil
  else
    vim.bo[buf]["makeprg"] = ("zig build-exe -fno-emit-bin " .. file)
    vim.b[buf]["build_cmd"] = ("zig build-exe -fno-emit-bin " .. file)
    vim.b[buf]["run_cmd"] = ("zig run -freference-trace=10 " .. file)
    return nil
  end
end
set_build_cmds(vim.api.nvim_get_current_buf())
local function _398_()
  if (vim.bo.filetype == "zig") then
    return set_build_cmds(vim.api.nvim_get_current_buf())
  else
    return nil
  end
end
vim.api.nvim_create_autocmd({"BufEnter", "BufWritePost", "DirChanged"}, {group = vim.api.nvim_create_augroup("zig_build_cmds", {clear = true}), callback = _398_})
local function test_name()
  local node = current_node()
  local test
  if (node and (node:type() == "test_declaration")) then
    test = node
  else
    test = find_ancestor_by_type(node, "test_declaration")
  end
  local name = (test and test:named_child(0))
  local case_401_ = (name and name:type())
  if (case_401_ == "identifier") then
    return text_of(name)
  elseif (case_401_ == "string") then
    local content = child_of_type(name, "string_content")
    return (content and text_of(content))
  else
    return nil
  end
end
local function zig_test_at()
  local name = test_name()
  local file = vim.api.nvim_buf_get_name(0)
  local build = build_file()
  local in_build = (build and vim.startswith(file, (vim.fs.dirname(build) .. "/")))
  local filters = (in_build and table.concat(vim.fn.readfile(build), "\n"):find("\"test-filter\"", 1, true))
  if (in_build and (filters or not name)) then
    return {name = name}
  else
    local _403_
    if name then
      _403_ = (" --test-filter " .. vim.fn.shellescape(name, 1))
    else
      _403_ = ""
    end
    return {term = ("zig test " .. vim.fn.shellescape(file, 1) .. _403_)}
  end
end
if (_G.Utils and _G.Utils.test_at) then
  _G.Utils.test_at["zig"] = zig_test_at
else
end
local function zig_pick_step()
  local function _407_(out)
    if (0 ~= out.code) then
      return vim.notify(out.stderr, vim.log.levels.ERROR)
    else
      local steps
      do
        local tbl_26_ = {}
        local i_27_ = 0
        for _, line in ipairs(vim.split(out.stdout, "\n")) do
          local val_28_ = line:match("^%s+(%S+)")
          if (nil ~= val_28_) then
            i_27_ = (i_27_ + 1)
            tbl_26_[i_27_] = val_28_
          else
          end
        end
        steps = tbl_26_
      end
      local function _409_(step)
        if step then
          vim.g.run_cmd = ("zig build " .. step)
          return _G.Utils.run()
        else
          return nil
        end
      end
      return vim.ui.select(steps, {prompt = "zig build step"}, _409_)
    end
  end
  return vim.system({"zig", "build", "-l"}, {text = true}, vim.schedule_wrap(_407_))
end
return vim.keymap.set("n", "<leader>ms", zig_pick_step, {buffer = 0, desc = "zig build step into run_cmd"})
