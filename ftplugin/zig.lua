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
local function add_param(found, name, type)
  local params = child_of_type(found, "parameters")
  local _let_33_ = edit_callers(found, add_arg(name, has_self(params), params:named_child_count()), ("added " .. name .. " to"))
  local row = _let_33_[1]
  local col = _let_33_[2]
  local fn_node = refind_fn(row, col)
  local params0 = child_of_type(fn_node, "parameters")
  local body = field(fn_node, "body")
  local _, _0, end_row = body:range()
  local brow, bcol = body:start()
  local prow, pcol = params0:start()
  local indent = line_indent(fn_node:start())
  local one_line = (brow == end_row)
  local param = (name .. ": " .. type)
  if not uses(body, name) then
    local _34_
    if one_line then
      _34_ = ("\n" .. indent)
    else
      _34_ = ""
    end
    insert_text(brow, (bcol + 1), ("\n" .. indent .. "    _ = " .. name .. ";" .. _34_))
  else
  end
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
local function remove_param(found, name, index)
  local params = child_of_type(found, "parameters")
  local _let_39_ = edit_callers(found, remove_arg(index, has_self(params), params:named_child_count()), ("took " .. name .. " out of"))
  local row = _let_39_[1]
  local col = _let_39_[2]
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
    local _let_41_ = list_item_range(child_of_type(fn_node, "parameters"):named_child(index))
    local sr = _let_41_[1]
    local sc = _let_41_[2]
    local er = _let_41_[3]
    local ec = _let_41_[4]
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
  local query = vim.treesitter.query.parse("zig", "(variable_declaration (identifier) @name)")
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
local function container_fields(node)
  local tbl_26_ = {}
  local i_27_ = 0
  for child in node:iter_children() do
    local val_28_
    do
      local name = field(child, "name")
      local type = field(child, "type")
      if ((child:type() == "container_field") and not child:has_error() and (text_of(name) ~= "_")) then
        val_28_ = {name = text_of(name), type = (type and resolve(text_of(type)))}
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
    local or_81_ = found
    if not or_81_ then
      if ((child:type() == "function_declaration") and (text_of(field(child, "name")) == name)) then
        or_81_ = child
      else
        or_81_ = nil
      end
    end
    found = or_81_
  end
  return found
end
local function formats_3f(type, self_name)
  local or_83_ = (type == self_name)
  if not or_83_ then
    local value = decl_value(type)
    or_83_ = (value and containers[value:type()] and container_method(value, "format") and true)
  end
  return or_83_
end
local function enum_3f(type)
  local value = decl_value(type)
  return (value and (value:type() == "enum_declaration"))
end
local function error_set_3f(type)
  local or_85_ = (type == "anyerror") or vim.startswith(type, "error{")
  if not or_85_ then
    local value = decl_value(type)
    or_85_ = (value and (value:type() == "error_set_declaration"))
  end
  return or_85_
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
  local case_94_ = collection(type0)
  if ((_G.type(case_94_) == "table") and (case_94_.kind == "map") and (nil ~= case_94_.key) and (nil ~= case_94_.value)) then
    local key = case_94_.key
    local value = case_94_.value
    local k, ktype = deref("e.key_ptr.*", key)
    local v, vtype = deref("e.value_ptr.*", value)
    return {"try w.writeAll(\"{ \");", "{", ("    var it = " .. expr0 .. ".iterator();"), "    var i: usize = 0;", "    while (it.next()) |e| : (i += 1) {", "        if (i != 0) try w.writeAll(\", \");", ("        try w.print(\"{" .. spec(ktype, self_name) .. "}: {" .. spec(vtype, self_name) .. "}\", .{ " .. k .. ", " .. v .. " });"), "    }", "}", "try w.writeAll(\" }\");"}
  elseif ((_G.type(case_94_) == "table") and (case_94_.kind == "list") and (case_94_.elem == "u8")) then
    return {("try w.print(\"{s}\", .{" .. expr0 .. ".items});")}
  elseif ((_G.type(case_94_) == "table") and (nil ~= case_94_.kind) and (nil ~= case_94_.elem)) then
    local kind = case_94_.kind
    local elem = case_94_.elem
    local item, itype = deref("item", elem)
    local _95_
    if (kind == "list") then
      _95_ = ".items"
    else
      _95_ = ""
    end
    return {"try w.writeAll(\"[\");", ("for (" .. expr0 .. _95_ .. ", 0..) |item, i| {"), "    if (i != 0) try w.writeAll(\", \");", ("    try w.print(\"{" .. spec(itype, self_name) .. "}\", .{" .. item .. "});"), "}", "try w.writeAll(\"]\");"}
  else
    local _ = case_94_
    if inner then
      local function _97_(_241, _242)
        return format_value(_241, _242, self_name)
      end
      return unwrap(expr0, inner, _97_, "try w.writeAll(\"null\");")
    else
      return {("try w.print(\"{" .. spec(type0, self_name) .. "}\", .{" .. expr0 .. "});")}
    end
  end
end
local function json_value(expr, type)
  local expr0, type0 = deref(expr, type)
  local inner = optional_collection(type0)
  local case_100_ = collection(type0)
  if ((_G.type(case_100_) == "table") and (case_100_.kind == "map") and (nil ~= case_100_.key)) then
    local key = case_100_.key
    if (spec(key) == "s") then
      return {"{", "    try jws.beginObject();", ("    var it = " .. expr0 .. ".iterator();"), "    while (it.next()) |e| {", "        try jws.objectField(e.key_ptr.*);", "        try jws.write(e.value_ptr.*);", "    }", "    try jws.endObject();", "}"}
    else
      return {"{", "    try jws.beginArray();", ("    var it = " .. expr0 .. ".iterator();"), "    while (it.next()) |e| {", "        try jws.beginArray();", "        try jws.write(e.key_ptr.*);", "        try jws.write(e.value_ptr.*);", "        try jws.endArray();", "    }", "    try jws.endArray();", "}"}
    end
  elseif ((_G.type(case_100_) == "table") and (case_100_.kind == "list")) then
    return {("try jws.write(" .. expr0 .. ".items);")}
  else
    local _ = case_100_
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
  local function _104_(_241)
    return ("try w.writeAll(\"" .. _241 .. "\");")
  end
  write = _104_
  local written
  local function _105_(_241)
    return _241:match("^try w%.writeAll%(\"(.*)\"%);$")
  end
  written = _105_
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
  local function _109_(_241)
    return (_241:gsub("{", "{{"):gsub("}", "}}"))
  end
  escape = _109_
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
    for _, _117_ in ipairs(exprs) do
      local expr = _117_[1]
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
      local _119_
      if (i == 1) then
        _119_ = ""
      else
        _119_ = ", "
      end
      label = (_119_ .. "." .. f.name .. " = ")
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
  local _130_
  if uses_self then
    _130_ = signature
  else
    _130_ = signature:gsub("self: ", "_: ", 1)
  end
  lines = {(indent .. "pub fn " .. _130_ .. " {")}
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
  local _136_
  if (last:type() == "{") then
    _136_ = "\n"
  else
    _136_ = "\n\n"
  end
  text = (_136_ .. table.concat(lines, "\n") .. "\n" .. indent)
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
  local and_139_ = (kind == "struct")
  if and_139_ then
    local any = false
    for _, f in ipairs(fields) do
      any = (any or not f.type)
    end
    and_139_ = any
  end
  return and_139_
end
local function generates_3f(node)
  local kind = containers[node:type()]
  return not (untagged_3f(kind, node) or tuple_3f(kind, container_fields(node)))
end
local function gen_method(node, method)
  local kind = containers[node:type()]
  local fields = container_fields(node)
  local uses_self
  local or_140_ = (kind ~= "struct")
  if not or_140_ then
    local any = false
    for _, f in ipairs(fields) do
      any = (any or not no_value_3f(f))
    end
    or_140_ = any
  end
  uses_self = or_140_
  local _let_141_ = methods[method]
  local signature = _let_141_.signature
  local body = _let_141_.body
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
    local _let_149_ = vim.api.nvim_buf_get_extmark_by_id(0, cascade_ns, mark, {})
    local row = _let_149_[1]
    local col = _let_149_[2]
    local parser = vim.treesitter.get_parser(0, "zig")
    parser:parse()
    gen_method(container_at(parser:named_node_for_range({row, col, row, col})), method)
  end
  vim.api.nvim_buf_clear_namespace(0, cascade_ns, 0, -1)
  local _150_
  if (1 == #marks) then
    _150_ = ""
  else
    _150_ = "s"
  end
  return vim.notify((method .. " on " .. #marks .. " type" .. _150_))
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
    local _155_
    if tried_3f(call) then
      _155_ = "Remove_Try"
    else
      _155_ = "Add_Try"
    end
    table.insert(actions, {title = _155_, action = zig_toggle_try})
  else
  end
  for _, _158_ in ipairs(param_actions) do
    local label = _158_[1]
    local name = _158_[2]
    local type = _158_[3]
    local _159_
    if param_index(params, name) then
      _159_ = "Remove_"
    else
      _159_ = "Add_"
    end
    local function _161_()
      return zig_toggle_param(name, type)
    end
    table.insert(actions, {title = (_159_ .. label), action = _161_})
  end
  return actions
end
local function method_actions(container)
  local actions = {}
  for _, _162_ in ipairs({{"format", "Format"}, {"jsonStringify", "JsonStringify"}}) do
    local method = _162_[1]
    local label = _162_[2]
    local _163_
    if container_method(container, method) then
      _163_ = "Update_"
    else
      _163_ = "Make_"
    end
    local function _165_()
      return zig_gen_method(method)
    end
    table.insert(actions, {title = (_163_ .. label), action = _165_})
    if (#cascade(container, method) > 1) then
      local function _166_()
        return zig_cascade_method(method)
      end
      table.insert(actions, {title = ("Cascade_" .. label), action = _166_})
    else
    end
  end
  return actions
end
local function zig_actions(params)
  local node = node_at(params)
  local fn_node = fn_at(node)
  local container = container_at(node)
  local toggles
  local _168_
  if vim.g.zig_fix_all then
    _168_ = ": On"
  else
    _168_ = ": Off"
  end
  local function _170_()
    return zig_toggle("zig_fix_all", "fix all")
  end
  local _171_
  if vim.g.zig_organise_imports then
    _171_ = ": On"
  else
    _171_ = ": Off"
  end
  local function _173_()
    return zig_toggle("zig_organise_imports", "organise imports")
  end
  toggles = {{title = ("Toggle_FixAll" .. _168_), action = _170_}, {title = ("Toggle_OrganiseImports" .. _171_), action = _173_}}
  local actions
  if (fn_node and field(fn_node, "body")) then
    actions = fn_actions(fn_node, node)
  else
    actions = {}
  end
  if (container and generates_3f(container)) then
    vim.list_extend(actions, method_actions(container))
  else
  end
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
local function _178_(args)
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
vim.api.nvim_create_autocmd("BufWritePre", {group = group, buffer = 0, callback = _178_})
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
local function _182_()
  if (vim.bo.filetype == "zig") then
    return set_build_cmds(vim.api.nvim_get_current_buf())
  else
    return nil
  end
end
vim.api.nvim_create_autocmd({"BufEnter", "BufWritePost", "DirChanged"}, {group = vim.api.nvim_create_augroup("zig_build_cmds", {clear = true}), callback = _182_})
local function test_name()
  local node = current_node()
  local test
  if (node and (node:type() == "test_declaration")) then
    test = node
  else
    test = find_ancestor_by_type(node, "test_declaration")
  end
  local name = (test and test:named_child(0))
  local case_185_ = (name and name:type())
  if (case_185_ == "identifier") then
    return text_of(name)
  elseif (case_185_ == "string") then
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
    local _187_
    if name then
      _187_ = (" --test-filter " .. vim.fn.shellescape(name, 1))
    else
      _187_ = ""
    end
    return {term = ("zig test " .. vim.fn.shellescape(file, 1) .. _187_)}
  end
end
if (_G.Utils and _G.Utils.test_at) then
  _G.Utils.test_at["zig"] = zig_test_at
else
end
local function zig_pick_step()
  local function _191_(out)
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
      local function _193_(step)
        if step then
          vim.g.run_cmd = ("zig build " .. step)
          return _G.Utils.run()
        else
          return nil
        end
      end
      return vim.ui.select(steps, {prompt = "zig build step"}, _193_)
    end
  end
  return vim.system({"zig", "build", "-l"}, {text = true}, vim.schedule_wrap(_191_))
end
return vim.keymap.set("n", "<leader>ms", zig_pick_step, {buffer = 0, desc = "zig build step into run_cmd"})
