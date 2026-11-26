;; <leader>mr runs typst watch on the file and opens the pdf in zathura,
;; <leader>mt autosaves. fnl/pdf.fnl has the rest

(set vim.bo.errorformat (table.concat ["%f:%l:%c: %trror: %m"
                                       "%f:%l:%c: %tarning: %m"
                                       "%-G%.%#"]
                                      ","))

;; typst prints the paths relative to its cwd, made absolute here so a :cd
;; afterwards does not break the quickfix list
(fn absolute [line cwd]
  (pick-values 1
               (line:gsub "^([^/][^:]*)(:%d+:%d+: )"
                          (fn [path rest] (.. cwd "/" path rest)))))

(fn start [buf done]
  (let [file (vim.api.nvim_buf_get_name buf)
        cwd (vim.fn.getcwd)]
    (var pending "")
    (var lines [])
    (var compiled false)

    (fn on_output [_ data]
      (tset data 1 (.. pending (. data 1)))
      (set pending (table.remove data))
      (each [_ line (ipairs data)]
        (if (line:find "^%[[%d:]+%] compiling")
            (do
              (set lines [])
              (set compiled false)
              (Pdf.compiling buf))
            (line:find "^%[[%d:]+%] compiled")
            (set compiled true)
            compiled
            (table.insert lines (absolute line cwd))))
      (when compiled
        (Pdf.compiled buf lines)))

    (Pdf.spawn [:typst :watch :--diagnostic-format :short file]
               {:on_stderr on_output :on_exit done})))

(Pdf.attach {:name :typst : start})
