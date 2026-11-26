; -- A per project shadafile
; -- https://www.reddit.com/r/neovim/comments/1hkpgar/a_per_project_shadafile/

(set vim.opt.shadafile ((fn []
                          (local data (vim.fn.stdpath :data))
                          (var cwd (vim.fn.getcwd))
                          (set cwd (or (vim.fs.root cwd :.git) cwd))
                          ;; a hash, base64 of a deep path is longer than a
                          ;; file name may be
                          (local file
                                 (vim.fs.joinpath data :project_shada
                                                  (vim.fn.sha256 cwd)))
                          (vim.fn.mkdir (vim.fs.dirname file) :p)
                          file)))

;; Return to last edit position when opening files (You want this!))
; autocmd BufReadPost *
;      \ if line("'\"") > 0 && line("'\"") <= line("$") |
;      \   exe "normal! g`\"" |
;      \ endif

;; autocmd callbacks below end in nil: returning a truthy value (vim.cmd and
;; vim.fn.execute return "", mkdir returns 1) deletes the autocmd after one run
(vim.api.nvim_create_autocmd :BufReadPost
                             {:callback #(let [line vim.fn.line]
                                           (when (and (> (line "'\"") 0)
                                                      (<= (line "'\"")
                                                          (line "$")))
                                             (vim.fn.execute "normal! g`\""))
                                           nil)})

(vim.api.nvim_create_autocmd :TextYankPost {:callback #(vim.hl.hl_op)})

;; Make parent folders if they don't exist, only for real files (not oil:// and
;; other buffers that write through a plugin)
(vim.api.nvim_create_autocmd :BufWritePre
                             {:pattern "*"
                              :callback (fn [args]
                                          (when (and (= (. vim.bo args.buf
                                                           :buftype)
                                                        "")
                                                     (not (args.match:find "://"
                                                                           1
                                                                           true)))
                                            (vim.fn.mkdir (vim.fn.fnamemodify args.match
                                                                              ":p:h")
                                                          :p))
                                          nil)})

;; absolute numbers while inserting, per window, and only put back in the
;; windows it was taken from
(vim.api.nvim_create_autocmd :InsertEnter
                             {:callback #(when vim.wo.relativenumber
                                           (set vim.wo.relativenumber false)
                                           (set vim.w.rnu_insert true))})

(vim.api.nvim_create_autocmd :InsertLeave
                             {:callback #(when vim.w.rnu_insert
                                           (set vim.wo.relativenumber true)
                                           (set vim.w.rnu_insert nil))})

;; with several files, load the last one and come back to the first. on
;; VimEnter, since filetype detection is still off while init runs
(vim.api.nvim_create_autocmd :VimEnter
                             {:nested true
                              :callback #(when (> (vim.fn.argc) 1)
                                           (vim.cmd "silent blast | silent bfirst")
                                           nil)})

(vim.api.nvim_create_user_command :Gitadd
                                  (fn []
                                    (local filename (vim.fn.expand "%"))
                                    (vim.cmd "!git add %")
                                    (vim.notify (.. "Git added '" filename "'")))
                                  {})

(vim.api.nvim_create_user_command :Chmodx
                                  (fn []
                                    (local filename (vim.fn.expand "%"))
                                    (vim.cmd "!chmod +x %")
                                    (vim.notify (.. "Given execution rights to '"
                                                    filename "'")))
                                  {})

(vim.api.nvim_create_user_command :Rmf #(vim.cmd "!rm -f %") {})

;; only expand when the abbreviation is the whole : command, so a W or E in
;; a search or a :s pattern stays as typed
(each [from to (pairs {:W :w
                       :Q :q
                       :WQ :wq
                       :Wq :wq
                       :WQA :wqa
                       :Wqa :wqa
                       :QA :qa
                       :Qa :qa
                       :E :e
                       :gitadd :Gitadd
                       :chmodx :Chmodx
                       :rmf :Rmf
                       :fnl :Fnl})]
  (vim.keymap.set :ca from #(if (and (= (vim.fn.getcmdtype) ":")
                                     (= (vim.fn.getcmdline) from))
                                to
                                from) {:expr true}))

;; https://www.reddit.com/r/neovim/comments/1jpbc7s/disable_virtual_text_if_there_is_diagnostic_in/

(vim.diagnostic.config {:virtual_text true
                        :virtual_lines {:current_line true}
                        :underline true
                        :update_in_insert false})

;; the virtual_text setting while it is hidden, nil while it shows.
;; vim.diagnostic.config redraws every buffer, so it only runs when the cursor
;; moves onto or off a line with diagnostics
(var og_virt_text nil)

(vim.api.nvim_create_autocmd [:CursorMoved :DiagnosticChanged]
                             {:group (vim.api.nvim_create_augroup :diagnostic_only_virtlines
                                                                  {})
                              :callback (fn []
                                          (let [lines (. (vim.diagnostic.config)
                                                         :virtual_lines)
                                                lnum (- (. (vim.api.nvim_win_get_cursor 0)
                                                           1)
                                                        1)
                                                hide? (and (= (type lines)
                                                              :table)
                                                           lines.current_line
                                                           (not (vim.tbl_isempty (vim.diagnostic.get 0
                                                                                                     {: lnum}))))]
                                            (if (and hide? (= og_virt_text nil))
                                                (do
                                                  (set og_virt_text
                                                       (. (vim.diagnostic.config)
                                                          :virtual_text))
                                                  (vim.diagnostic.config {:virtual_text false}))
                                                (and (not hide?)
                                                     (not= og_virt_text nil))
                                                (do
                                                  (vim.diagnostic.config {:virtual_text og_virt_text})
                                                  (set og_virt_text nil))))
                                          nil)})

;; a new file called f or fe in the working directory is a typo for a
;; <leader>f map, delete it after the write. one that already existed stays
(vim.api.nvim_create_autocmd :BufWritePre
                             {:pattern [:f :fe]
                              :callback (fn [args]
                                          (tset vim.b args.buf :typo_file
                                                (and (= (vim.fn.fnamemodify args.match
                                                                            ":p:h")
                                                        (vim.fn.getcwd))
                                                     (= (vim.fn.filereadable args.match)
                                                        0)))
                                          nil)})

(vim.api.nvim_create_autocmd :BufWritePost
                             {:pattern [:f :fe]
                              :callback (fn [args]
                                          (when (. vim.b args.buf :typo_file)
                                            (vim.fn.delete args.match))
                                          nil)})

;; opened mid session (oil, a picker) other buffers are still open, some unsaved
(fn only-pdf? [pdf-buf]
  (accumulate [only true _ b (ipairs (vim.fn.getbufinfo {:buflisted 1}))]
    (and only (or (= b.bufnr pdf-buf) (and (= b.name "") (= b.changed 0))))))

;; a pdf with a typst or markdown source next to it (<leader>mr writes main.pdf
;; beside main.typ or main.md) opens the source instead, the pdf buffer goes. a
;; pdf without one opens in zathura, detached, and neovim quits when the pdf was
;; all it had open
(vim.api.nvim_create_autocmd [:BufReadPre :BufNewFile]
                             {:pattern :*.pdf
                              :callback (fn [args]
                                          (let [pdf (vim.fn.fnamemodify args.file
                                                                        ":p")
                                                src (accumulate [found nil _ ext (ipairs [:.typ
                                                                                          :.md])]
                                                      (or found
                                                          (let [f (.. (vim.fn.fnamemodify pdf
                                                                                          ":r")
                                                                      ext)]
                                                            (when (= 1
                                                                     (vim.fn.filereadable f))
                                                              f))))]
                                            (when src
                                              (vim.schedule (fn []
                                                              (vim.cmd.edit src)
                                                              (when (vim.api.nvim_buf_is_valid args.buf)
                                                                (vim.api.nvim_buf_delete args.buf
                                                                                         {:force true})))))
                                            (when (and (not src)
                                                       (= 1
                                                          (vim.fn.filereadable pdf)))
                                              (vim.schedule (fn []
                                                              (vim.fn.jobstart [:zathura
                                                                                pdf]
                                                                               {:detach true})
                                                              (if (only-pdf? args.buf)
                                                                  (vim.cmd :qa!)
                                                                  (vim.api.nvim_buf_delete args.buf
                                                                                           {:force true})))))
                                            nil))})
