;; <leader>mr builds a pdf with pandoc and typst on every write and opens it in
;; zathura, <leader>mt autosaves. fnl/pdf.fnl has the rest

;; pandoc says [WARNING], typst says error: about the .typ pandoc made, the
;; lines after that show the typst around it
(set vim.bo.errorformat (table.concat ["%trror: %m" "%tarning: %m" "%+G%.%#"]
                                      ","))

(local metadata (. (vim.api.nvim_get_runtime_file :pandoc/metadata.yaml false)
                   1))

(fn message [line]
  (pick-values 1 (line:gsub "^%[WARNING%] " "warning: ")))

;; a write while pandoc runs builds once more after it
(local runs {})

(fn build [buf]
  (let [run (or (. runs buf) {})
        file (vim.api.nvim_buf_get_name buf)]
    (tset runs buf run)
    (if (Pdf.alive? run.job)
        (set run.again true)
        (do
          (Pdf.compiling buf)
          (set run.job
               (Pdf.spawn [:pandoc
                           file
                           :--pdf-engine=typst
                           :--metadata-file
                           metadata
                           :-o
                           (Pdf.pdf_of buf)]
                          {:cwd (vim.fn.fnamemodify file ":p:h")
                           :stderr_buffered true
                           :on_stderr (fn [_ data]
                                        (set run.lines
                                             (icollect [_ line (ipairs data)]
                                               (when (not= "" line)
                                                 (message line)))))
                           :on_exit (fn [_ code]
                                      (let [lines (or run.lines [])
                                            said (accumulate [found false _ line (ipairs lines)]
                                                   (or found
                                                       (line:find "^error: ")))]
                                        ;; pandoc's own failures have no error: line
                                        (when (and (not= 0 code) (not said))
                                          (table.insert lines 1
                                                        (.. "error: pandoc exited with "
                                                            code)))
                                        (Pdf.compiled buf lines))
                                      (let [again run.again]
                                        (set run.lines nil)
                                        (set run.again false)
                                        (when (and again
                                                   (vim.api.nvim_buf_is_loaded buf)
                                                   (Pdf.alive? (. vim.b buf
                                                                  :pdf_build)))
                                          (build buf))))}))))))

(fn start [buf]
  (build buf)
  true)

(Pdf.attach {:name :pandoc : start :write build})
