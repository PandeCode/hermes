;; comments wrap at 'textwidth' while typing and code never does, and
;; <leader>cw rewraps the comment under the cursor with gw. both leave the code
;; in a comment alone, it sits five or more spaces or a tab after the marker:
;;
;;     //! prose that gw wraps
;;     //!
;;     //!     const x = f();
;;
;; <leader>cw also keeps the lines of a ``` fence and lines without a space
;; after the marker, a shebang or a language name before a string

;; the line comment marker line starts with, from 'comments'. the flags left
;; out are block comments and bullets, > is a quote in markdown and mail
(fn marker [line]
  (let [text (vim.trim line)]
    (accumulate [found nil _ part (ipairs (vim.split vim.bo.comments ","
                                                     {:plain true}))]
      (let [(flags lead) (part:match "^([^:]*):(.+)$")]
        (if (and lead (not (flags:find "[smef]")) (not= lead ">")
                 (vim.startswith text lead)
                 (> (length lead) (length (or found ""))))
            lead
            found)))))

;; the indent with the marker, and the text after them
(fn split [line]
  (let [lead (marker line)]
    (when lead
      (let [(_ stop) (line:find lead 1 true)]
        (values (line:sub 1 stop) (line:sub (+ stop 1)))))))

(fn code? [text]
  (not= nil (or (text:find "^     ") (text:find "^ ?\t"))))

;; the first and last line of the comment around row, all with one marker
(fn block-around [row]
  (let [head (split (vim.fn.getline row))
        same? #(and (<= 1 $ (vim.fn.line "$"))
                    (= head (split (vim.fn.getline $))))]
    (when head
      (var first row)
      (var last row)
      (while (same? (- first 1)) (set first (- first 1)))
      (while (same? (+ last 1)) (set last (+ last 1)))
      (values first last))))

;; [first last] for each run of prose lines from first to last
(fn prose-runs [first last]
  (let [runs []]
    (var fenced false)
    (var open nil)
    (for [row first last]
      (let [(_ text) (split (vim.fn.getline row))
            fence (text:find "^%s*```")]
        (if (or fenced fence (code? text) (not (text:find "^ +%S")))
            (set open nil)
            open
            (tset open 2 row)
            (do
              (set open [row row])
              (table.insert runs open)))
        (when fence (set fenced (not fenced)))))
    runs))

(fn format [first last]
  (for [row first last]
    (let [line (vim.fn.getline row)
          bare (line:gsub "%s+$" "")]
      (when (not= line bare) (vim.fn.setline row bare))))
  ;; last run first, so the rows of the others stay right
  (let [runs (prose-runs first last)]
    (for [i (length runs) 1 -1]
      (let [[from to] (. runs i)]
        (vim.cmd (string.format "keepjumps normal! %dGgw%dG" from to))))))

;; the cursor stays on its word and the window where it is. gw takes in a whole
;; closed fold, and it asks indentexpr about every line, which parses the
;; buffer again each time
(fn format-under-cursor []
  (let [(first last) (block-around (vim.fn.line "."))]
    (when (and first vim.bo.modifiable)
      (let [ns (vim.api.nvim_create_namespace :comment_format)
            [row col] (vim.api.nvim_win_get_cursor 0)
            cursor (vim.api.nvim_buf_set_extmark 0 ns (- row 1) col {})
            view (vim.fn.winsaveview)
            folds vim.wo.foldenable
            indentexpr vim.bo.indentexpr]
        (set vim.wo.foldenable false)
        (set vim.bo.indentexpr "")
        (format first last)
        (set vim.bo.indentexpr indentexpr)
        (set vim.wo.foldenable folds)
        (let [[r c] (vim.api.nvim_buf_get_extmark_by_id 0 ns cursor {})]
          (vim.fn.winrestview {:topline view.topline :lnum (+ r 1) :col c}))
        (vim.api.nvim_buf_clear_namespace 0 ns 0 -1)))))

(vim.keymap.set :n :<leader>cw format-under-cursor {:desc "Wrap comment"})

;; c in 'formatoptions' wraps comments while typing. it also takes bullets, a
;; line of code that starts with * and a // in a string for comments, so it is
;; on only while the cursor is on a line that starts with a marker
(fn wrap-comments []
  (let [(_ text) (split (vim.api.nvim_get_current_line))
        on (and text (not (code? text)))
        options vim.bo.formatoptions]
    (if (and on (not (options:find :c)))
        (set vim.bo.formatoptions (.. options :c))
        (and (not on) (options:find :c))
        (set vim.bo.formatoptions (options:gsub :c "")))
    nil))

;; . and <c-r> insert without InsertCharPre
(vim.api.nvim_create_autocmd [:InsertEnter :InsertCharPre]
                             {:callback wrap-comments})

;; t wraps everything while typing. some of neovim's ftplugins turn it on,
;; which is right only where the filetype has a width of its own, a commit
;; message or a mail
(vim.api.nvim_create_autocmd :InsertEnter
                             {:callback #(when (= vim.bo.textwidth
                                                  vim.go.textwidth)
                                           (vim.opt_local.formatoptions:remove :t))})

;; neovim's mail ftplugin sets its 72 only when there is no width yet
(vim.api.nvim_create_autocmd :FileType
                             {:pattern [:mail :gitsendemail]
                              :callback #(set vim.bo.textwidth 72)})

;; the language of the fence around row of a //! header, nil outside of one
(fn header-fence [buf row]
  (var top row)
  (let [line #(. (vim.api.nvim_buf_get_lines buf $ (+ $ 1) false) 1)]
    (while (and (< 0 top) (vim.startswith (line (- top 1)) "//!"))
      (set top (- top 1)))
    (accumulate [open nil _ text (ipairs (vim.api.nvim_buf_get_lines buf top
                                                                     row false))]
      (let [lang (text:match "^//!%s*```(.*)$")]
        (if (not lang) open
            open nil
            (vim.trim lang))))))

;; (#code-line! @capture) on a //! line: the capture becomes the line without
;; the marker and with its line end. #offset! has no way to keep the line end,
;; and without it a // in the code runs on into the next line. a line of a
;; diagram fence only gives its line end
(vim.treesitter.query.add_directive :code-line!
                                    (fn [captures _ source pred metadata]
                                      (let [id (. pred 2)
                                            node (. captures id 1)
                                            (row col _ end) (node:range)
                                            fence (and (= (type source) :number)
                                                       (header-fence source row))]
                                        (tset metadata id
                                              {:range [row
                                                       (if (and fence
                                                                (not= fence
                                                                      :zig))
                                                           end
                                                           (+ col 3))
                                                       (+ row 1)
                                                       0]})))
                                    {:force true})
