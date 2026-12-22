(vim.loader.enable)

;; none-ls and trouble still use the old names, and nvim answers with a popup.
;; TODO: drop this once they have moved on
(each [old new (pairs {:uri_from_bufnr :from_buf
                       :uri_from_fname :from_fname
                       :uri_to_bufnr :to_buf
                       :uri_to_fname :to_fname})]
  (local f (?. vim :uri new))
  (when f (tset vim old f)))

;; before any include, keymaps take the leader at the time they are set
(set vim.g.mapleader " ")
(set vim.g.maplocalleader "\\")

(global Fennel nil)

;; fennel is on package.path only under the nix wrapper
(let [(ok? fennel) (pcall require :fennel)]
  (when ok?
    (fennel.install)
    (global Fennel fennel)))

(include :fnl.utils)

(include :fnl.options)
(include :fnl.keymaps)
(include :fnl.autocmds)

;; plenary still calls it, and nvim 0.14 answers with a popup. nonnil is its new
;; name. TODO: drop this once plenary has moved on
(when vim.nonnil
  (set vim.F.if_nil vim.nonnil))

(include :fnl.plugins)

(include :fnl.theme)
(include :fnl.statusline)
(include :fnl.tabline)

(include :fnl.lsp)
(include :fnl.dap)
(include :fnl.mcu)
(include :fnl.pdf)

; (vim.keymap.del :i :<c-k>)
;

(when Fennel
  (vim.api.nvim_create_user_command :Fnl
                                    (fn [opts]
                                      (vim.print (Fennel.eval opts.args)))
                                    {:nargs "+"}))
