vim.bo.errorformat = table.concat({"%-G%\\s%.%#", "%f:%l:%c: %m", "location:%\\s%#%f:%l:%c", "%-G%.%#"}, ",")
vim.b.build_cmd = "raco make -v %"
vim.b.run_cmd = "racket %"
vim.b.test_cmd = "raco test %"
return nil
