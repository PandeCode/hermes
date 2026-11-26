vim.bo.errorformat = table.concat({"%f:%l:%c: %trror: %m", "%f:%l:%c: %tarning: %m", "%-G%.%#"}, ",")
local function absolute(line, cwd)
  local function _1_(path, rest)
    return (cwd .. "/" .. path .. rest)
  end
  return (line:gsub("^([^/][^:]*)(:%d+:%d+: )", _1_))
end
local function start(buf, done)
  local file = vim.api.nvim_buf_get_name(buf)
  local cwd = vim.fn.getcwd()
  local pending = ""
  local lines = {}
  local compiled = false
  local function on_output(_, data)
    data[1] = (pending .. data[1])
    pending = table.remove(data)
    for _0, line in ipairs(data) do
      if line:find("^%[[%d:]+%] compiling") then
        lines = {}
        compiled = false
        Pdf.compiling(buf)
      elseif line:find("^%[[%d:]+%] compiled") then
        compiled = true
      elseif compiled then
        table.insert(lines, absolute(line, cwd))
      else
      end
    end
    if compiled then
      return Pdf.compiled(buf, lines)
    else
      return nil
    end
  end
  return Pdf.spawn({"typst", "watch", "--diagnostic-format", "short", file}, {on_stderr = on_output, on_exit = done})
end
return Pdf.attach({name = "typst", start = start})
