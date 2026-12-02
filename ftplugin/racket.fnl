;; <leader>mb compiles the file with raco make, <leader>mr runs it,
;; <leader>mt runs its test submodules with raco test. a .nvimrc.fnl sets
;; vim.g.* for a whole project. conjure has the repl on <localleader>

;; compile errors and rackunit's location: line for a failed check. the
;; indented context lines point into racket itself
(set vim.bo.errorformat (table.concat ["%-G%\\s%.%#"
                                       "%f:%l:%c: %m"
                                       "location:%\\s%#%f:%l:%c"
                                       "%-G%.%#"]
                                      ","))

(set vim.b.build_cmd "raco make -v %")
(set vim.b.run_cmd "racket %")
(set vim.b.test_cmd "raco test %")
