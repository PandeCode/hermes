vim.bo.errorformat = table.concat({"%trror: %m", "%tarning: %m", "%+G%.%#"}, ",")
local metadata = vim.api.nvim_get_runtime_file("pandoc/metadata.yaml", false)[1]
local function message(line)
  return (line:gsub("^%[WARNING%] ", "warning: "))
end
local runs = {}
local function build(buf)
  local run = (runs[buf] or {})
  local file = vim.api.nvim_buf_get_name(buf)
  runs[buf] = run
  if Pdf["alive?"](run.job) then
    run.again = true
    return nil
  else
    Pdf.compiling(buf)
    local function _1_(_, data)
      do
        local tbl_26_ = {}
        local i_27_ = 0
        for _0, line in ipairs(data) do
          local val_28_
          if ("" ~= line) then
            val_28_ = message(line)
          else
            val_28_ = nil
          end
          if (nil ~= val_28_) then
            i_27_ = (i_27_ + 1)
            tbl_26_[i_27_] = val_28_
          else
          end
        end
        run.lines = tbl_26_
      end
      return nil
    end
    local function _4_(_, code)
      do
        local lines = (run.lines or {})
        local said
        do
          local found = false
          for _0, line in ipairs(lines) do
            found = (found or line:find("^error: "))
          end
          said = found
        end
        if ((0 ~= code) and not said) then
          table.insert(lines, 1, ("error: pandoc exited with " .. code))
        else
        end
        Pdf.compiled(buf, lines)
      end
      local again = run.again
      run.lines = nil
      run.again = false
      if (again and vim.api.nvim_buf_is_loaded(buf) and Pdf["alive?"](vim.b[buf].pdf_build)) then
        return build(buf)
      else
        return nil
      end
    end
    run.job = Pdf.spawn({"pandoc", file, "--pdf-engine=typst", "--metadata-file", metadata, "-o", Pdf.pdf_of(buf)}, {cwd = vim.fn.fnamemodify(file, ":p:h"), stderr_buffered = true, on_stderr = _1_, on_exit = _4_})
    return nil
  end
end
local function start(buf)
  build(buf)
  return true
end
return Pdf.attach({name = "pandoc", start = start, write = build})
