;; a pdf built live from the buffer and shown in zathura, for ftplugins that
;; call Pdf.attach with a backend:
;;
;;     {:name "typst"                 ; statusline and quickfix title
;;      :start (fn [buf done] job)    ; starts building, calls done when it stops
;;      :write (fn [buf])}            ; optional, builds again after each write
;;
;; :start returns the build's job id, or true when there is no process to keep
;; and :write does the building. the backend reports each build with
;; Pdf.compiling and Pdf.compiled, its messages are read with the buffer's
;; errorformat
;;
;; <leader>mr starts the build and opens the pdf in zathura once a build is
;; clean. both are neovim's jobs, quitting neovim stops them. errors fill the
;; quickfix list, the statusline shows the two while they run. <leader>mr
;; again opens zathura if it was closed, or stops both
;;
;; <leader>mt toggles autosave for the buffer: it is written on every change
;; and on leaving insert mode, so the build runs. while autosave is on, the
;; errors of those builds are held back until you save by hand or nothing has
;; been written for 10 seconds
(global Pdf {})

(local idle_ms 10000)

;; per buffer state that is not shown in the statusline: the backend, the last
;; build, the hold timer and whether zathura was opened for this build
(local states {})

(fn st [buf]
  (or (. states buf) (let [s {:lines []
                              :compiled false
                              :opened false
                              :viewed false
                              :typing false}]
                       (tset states buf s)
                       s)))

(fn Pdf.alive? [job]
  (or (= job true) (and job (= -1 (. (vim.fn.jobwait [job] 0) 1)))))

(fn Pdf.spawn [cmd opts]
  (let [job (vim.fn.jobstart cmd opts)]
    (if (> job 0) job (vim.notify (.. (. cmd 1) " did not start")
                                  vim.log.levels.ERROR))))

(fn Pdf.pdf_of [buf]
  (.. (vim.fn.fnamemodify (vim.api.nvim_buf_get_name buf) ":p:r") :.pdf))

(fn set_status []
  (vim.cmd.redrawstatus {:bang true}))

(fn open_viewer [buf pdf]
  (tset vim.b buf :pdf_viewer
        (Pdf.spawn [:zathura pdf]
                   {:on_exit #(when (vim.api.nvim_buf_is_valid buf)
                                (tset vim.b buf :pdf_viewer nil)
                                (set_status))}))
  (set_status))

;; puts the last build's diagnostics in the quickfix list and opens zathura
;; after a clean build. nothing happens while the result is held
(fn show [buf]
  (let [s (st buf)
        efm (. vim.bo buf :errorformat)
        title (.. s.backend.name " "
                  (vim.fn.fnamemodify (vim.api.nvim_buf_get_name buf) ":~:."))]
    (when (and s.compiled (not s.typing))
      (let [items (. (vim.fn.getqflist {:lines s.lines : efm}) :items)
            errors (accumulate [n 0 _ e (ipairs items)]
                     (if (= e.type :e) (+ n 1) n))
            mine (= title (. (vim.fn.getqflist {:title 0}) :title))]
        (tset vim.b buf :pdf_errors errors)
        ;; a clean build only clears our own list, not a grep from in between
        (when (or mine (> (length items) 0))
          (Utils.set_qf title s.lines efm))
        (if (and (> errors 0) (not s.opened))
            (do
              (set s.opened true)
              (vim.cmd "botright copen")
              (vim.cmd "wincmd p"))
            (and mine (= 0 (length items)))
            (vim.cmd.cclose))
        (when (and (= 0 errors) (not s.viewed)
                   (= 1 (vim.fn.filereadable (Pdf.pdf_of buf))))
          (set s.viewed true)
          (open_viewer buf (Pdf.pdf_of buf))))
      (set_status))))

(fn Pdf.compiling [buf]
  (let [s (st buf)]
    (set s.lines [])
    (set s.compiled false)
    (set s.opened false)))

;; lines are the build's messages so far, a backend that streams them calls
;; this again with the longer list
(fn Pdf.compiled [buf lines]
  (let [s (. states buf)]
    ;; a build can end after its buffer was deleted
    (when (and s (vim.api.nvim_buf_is_loaded buf))
      (set s.lines lines)
      (set s.compiled true)
      (show buf))))

;; an autosave write, or a change while held, keeps the results back. the
;; timer lets them through after 10 seconds without a write
(fn release [buf]
  (let [s (st buf)]
    (when s.timer (s.timer:stop))
    (set s.typing false)
    (show buf)))

(fn hold [buf]
  (let [s (st buf)]
    (set s.typing true)
    (when (not s.timer) (set s.timer (vim.uv.new_timer)))
    (s.timer:stop)
    (s.timer:start idle_ms 0 (vim.schedule_wrap #(release buf)))))

(fn autosave [buf]
  (when (and (. vim.b buf :pdf_auto) (Pdf.alive? (. vim.b buf :pdf_build))
             (. vim.bo buf :modified) (= "" (. vim.bo buf :buftype))
             (not= "" (vim.api.nvim_buf_get_name buf)))
    (hold buf)
    (tset vim.b buf :autosaving true)
    (vim.cmd "silent! update")
    (tset vim.b buf :autosaving nil)
    ;; autocmds do not nest, BufWritePost does not see this write
    (let [s (st buf)]
      (when s.backend.write (s.backend.write buf)))))

(fn start [buf]
  (let [s (st buf)]
    (set s.viewed false)
    (set s.typing false)
    (vim.cmd "silent! wall")
    (tset vim.b buf :pdf_errors 0)
    (tset vim.b buf :pdf_build
          (s.backend.start buf #(when (vim.api.nvim_buf_is_valid buf)
                                  (tset vim.b buf :pdf_build nil)
                                  (set_status))))
    (set_status)))

(fn stop [buf]
  (let [build (. vim.b buf :pdf_build)]
    (if (= build true) (tset vim.b buf :pdf_build nil)
        build (vim.fn.jobstop build)))
  (let [viewer (. vim.b buf :pdf_viewer)]
    (when viewer (vim.fn.jobstop viewer)))
  (set_status))

(fn toggle []
  (let [buf (vim.api.nvim_get_current_buf)
        build (Pdf.alive? vim.b.pdf_build)
        viewer (Pdf.alive? vim.b.pdf_viewer)]
    (if (and build viewer) (stop buf) build
        (if (= 1 (vim.fn.filereadable (Pdf.pdf_of buf)))
            (open_viewer buf (Pdf.pdf_of buf))
            (vim.notify "no pdf yet" vim.log.levels.WARN)) (start buf))))

(fn toggle_autosave []
  (let [buf (vim.api.nvim_get_current_buf)]
    (if (. vim.b buf :pdf_auto)
        (do
          (tset vim.b buf :pdf_auto nil)
          (release buf))
        (tset vim.b buf :pdf_auto true))
    (set_status)))

(fn unload [buf]
  (let [s (. states buf)]
    (when (and s s.timer)
      (s.timer:stop)
      (s.timer:close))
    (stop buf)
    (tset states buf nil)))

(fn written [buf]
  (let [s (st buf)]
    (when (and s.backend.write (Pdf.alive? (. vim.b buf :pdf_build)))
      (s.backend.write buf))
    (when (not (. vim.b buf :autosaving))
      (release buf))))

;; autocmd callbacks must not return a value: a truthy one deletes the autocmd
(fn quiet [f]
  (fn [args]
    (f args.buf)
    nil))

(local group (vim.api.nvim_create_augroup :pdf_build {:clear true}))

(fn Pdf.attach [backend]
  ;; markdown also names lsp hover and other scratch buffers
  (when (= "" vim.bo.buftype)
    (let [buf (vim.api.nvim_get_current_buf)]
      (tset (st buf) :backend backend)
      (tset vim.b buf :pdf_tool backend.name)
      (vim.api.nvim_clear_autocmds {: group :buffer buf})
      (vim.api.nvim_create_autocmd [:BufDelete :BufWipeout]
                                   {: group
                                    :buffer buf
                                    :callback (quiet unload)})
      (vim.api.nvim_create_autocmd [:TextChanged :TextChangedI :InsertLeave]
                                   {: group
                                    :buffer buf
                                    :callback (quiet autosave)})
      (vim.api.nvim_create_autocmd :BufWritePost
                                   {: group
                                    :buffer buf
                                    :callback (quiet written)})
      (vim.keymap.set :n :<leader>mr toggle
                      {:buffer buf
                       :desc (.. backend.name " build and zathura")})
      (vim.keymap.set :n :<leader>mt toggle_autosave
                      {:buffer buf
                       :desc (.. backend.name
                                 " autosave, holds errors while typing")}))))
