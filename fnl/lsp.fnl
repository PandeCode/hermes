(local null_ls (require :null-ls))

(local problems [{:pattern "​" :name "ZERO WIDTH SPACE" :replacement ""}
                 ;; ​ (U+200B)
                 {:pattern " " :name "NON-BREAKING SPACE" :replacement " "}
                 ;;   (U+00A0)
                 {:pattern "﻿" :name "BYTE ORDER MARK" :replacement ""}
                 ;; ﻿ (U+FEFF)
                 {:pattern "‍" :name "ZERO WIDTH JOINER" :replacement ""}
                 ;; ‍ (U+200D)
                 {:pattern "‎" :name "RIGHT-TO-LEFT MARK" :replacement ""}
                 ;; ‎ (U+200E)
                 {:pattern "‏" :name "LEFT-TO-RIGHT MARK" :replacement ""}
                 ;; ‏ (U+200F)
                 ])

;; an empty filetypes list is what none-ls reads as every filetype
(local no_problems {:method null_ls.methods.DIAGNOSTICS
                    :filetypes {}
                    :generator {:fn (fn [params]
                                      (local diagnostics {})
                                      (each [i line (ipairs params.content)]
                                        (each [_ problem (ipairs problems)]
                                          (local (col end_col)
                                                 (line:find problem.pattern 1
                                                            true))
                                          (when (and col end_col)
                                            (table.insert diagnostics
                                                          {:row i
                                                           : col
                                                           :end_col (+ end_col
                                                                       1)
                                                           :source :no-problems
                                                           :message problem.name
                                                           :severity vim.diagnostic.severity.WARN}))))
                                      diagnostics)}})

;; a builtin whose command isn't on PATH stays unregistered, instead of
;; "failed to run generator" on every change. the toolsets profile decides what
;; is there, vale and markdownlint aren't in any
(fn when-installed [source]
  (let [command source._opts.command]
    (if (= (type command) :string)
        (source.with {:condition #(= 1 (vim.fn.executable command))})
        source)))

;; temp file sources (fish, deadnix, just, ...) write .null-ls_* next to the
;; buffer, so a new file in a folder that isn't there yet fails with "failed to
;; create temp file" on every change. they wait until the first save makes it
(fn when-folder-exists [source]
  (if source._opts.to_temp_file
      (source.with {:runtime_condition #(= 2
                                           (vim.fn.filewritable (vim.fs.dirname $.bufname)))})
      source))

(local sources [; Formatting
                null_ls.builtins.formatting.fnlfmt
                null_ls.builtins.formatting.stylua
                null_ls.builtins.formatting.gofmt
                null_ls.builtins.formatting.black
                null_ls.builtins.formatting.isort
                null_ls.builtins.formatting.nixfmt
                null_ls.builtins.formatting.clang_format
                null_ls.builtins.formatting.typstyle
                null_ls.builtins.formatting.just
                null_ls.builtins.formatting.gdformat
                null_ls.builtins.formatting.dart_format
                null_ls.builtins.formatting.prettierd
                null_ls.builtins.formatting.cmake_format
                null_ls.builtins.diagnostics.gdlint
                (null_ls.builtins.diagnostics.glslc.with {:extra_args [:--target-env=opengl]
                                                          ; use opengl instead of vulkan1.0
                                                          })
                null_ls.builtins.diagnostics.qmllint
                null_ls.builtins.diagnostics.vale
                null_ls.builtins.diagnostics.markdownlint
                null_ls.builtins.diagnostics.checkmake
                null_ls.builtins.diagnostics.cmake_lint
                null_ls.builtins.diagnostics.statix
                null_ls.builtins.diagnostics.deadnix
                null_ls.builtins.diagnostics.fish
                null_ls.builtins.hover.printenv
                null_ls.builtins.completion.spell
                null_ls.builtins.code_actions.statix])

(null_ls.setup {:sources (icollect [_ source (ipairs sources)]
                           (-> source when-installed when-folder-exists))})

(null_ls.register no_problems)

;; null-ls when it has a formatter for the filetype, the language server
;; otherwise, so a buffer is never formatted twice (nixd and nixfmt both did)
(fn lsp_format_with_fallback [_opts]
  (local opts (or _opts {}))
  (local bufnr (or opts.bufnr 0))
  (local get_available (. (require :null-ls.sources) :get_available))
  (local formatters
         (get_available (. vim.bo bufnr :filetype) null_ls.methods.FORMATTING))
  (local null_ls_formats? (not= nil (. formatters 1)))
  (local filter #(or (not null_ls_formats?) (= $.name :null-ls)))
  ;; nothing to format with: skip instead of the "no matching language servers" warning
  (local clients
         (vim.lsp.get_clients {: bufnr :method :textDocument/formatting}))
  (when (: (vim.iter clients) :any filter)
    (vim.lsp.buf.format {: bufnr
                         :async (or opts.async false)
                         :timeout_ms (or opts.timeout_ms 1000)
                         : filter})))

(vim.api.nvim_create_autocmd :BufWritePre
                             {:pattern "*"
                              ;; autosave writes (typst, firenvim) come on every change, so keep the text as typed
                              :callback (fn [args]
                                          (when (not (. vim.b args.buf
                                                        :autosaving))
                                            (lsp_format_with_fallback {:timeout_ms 500})))})

(vim.keymap.set [:n :v] :<leader>cf #(lsp_format_with_fallback))

(vim.lsp.inlay_hint.enable)

(local noice (require :noice.lsp))
(local snacks (require :snacks))

(fn n [k f d]
  (if d (vim.keymap.set :n k f {:desc (.. "LSP: " d)}) (vim.keymap.set :n k f)))

;; grr, a bare gr would make the builtin grn/gra/gri/grt/grx wait
(n :grr #(snacks.picker.lsp_references) "[G]oto [R]eferences")
(n :gI #(snacks.picker.lsp_implementations) "[G]oto [I]mplementation")
(n :<leader>ws #(snacks.picker.lsp_workspace_symbols) "[W]orkspace [S]ymbols")

(n :<leader>ei
   #(vim.lsp.inlay_hint.enable (not (vim.lsp.inlay_hint.is_enabled)))
   "Toggle Inlay")

;; khover shows a rendered diagram when there is one under the cursor
(local khover (require :khover))
(khover.setup {:hover noice.hover})
(n :K khover.hover "Hover Documentation")
;; TODO fix
;; nmap("<C-k>", noice.signature, "Signature Documentation")
;; TODO fix
(n :<leader>ltd vim.lsp.buf.type_definition "Type [D]efinition")
(n :<space>cl vim.lsp.codelens.run "[C]ode [L]ens")
(n :<F2> vim.lsp.buf.rename "[R]e[n]ame")
(n :<leader>ca vim.lsp.buf.code_action "[C]ode [A]ction")

(n :gd vim.lsp.buf.definition "[G]oto [D]efinition")
(n :gD vim.lsp.buf.declaration "[G]oto [D]eclaration")

;; each starts when a buffer of its filetype opens
(each [_ k (ipairs [;:emmylua_ls
                    :agda_ls
                    :asm_lsp
                    :ast_grep
                    :bashls
                    :cir_lsp_server
                    :clojure_lsp
                    ; :cmake ; in python vs rust
                    :fennel_ls
                    :janet_lsp
                    :glsl_analyzer
                    :neocmake
                    :nixd
                    :html
                    :cssls
                    :fish_lsp
                    :just
                    :omnisharp
                    :tinymist
                    :ocamllsp
                    :nushell
                    :denols
                    :jsonls
                    :pyrefly
                    :racket_langserver
                    :wasm_language_tools
                    :wgsl_analyzer
                    :zls
                    :matlab_ls
                    :gopls])]
  (vim.lsp.enable k))

(vim.lsp.config :matlab_ls
                {:settings {:MATLAB {:indexWorkspace true
                                     :installPath (vim.fn.expand "~/apps/matlab/installation/")
                                     :matlabConnectionTiming :onStart
                                     :telemetry false}}})

(vim.lsp.config :nixd
                {:settings {:nixd {:nixpkgs {:expr (or vim.g.nix_nixd_nixpkgs
                                                       "import <nixpkgs> {}")}
                                   :options {:nixos {:expr vim.g.nix_nixd_nixos_options}
                                             :home-manager {:expr vim.g.nix_nixd_home_manager_options}}
                                   :formatting {:command [:nixfmt]}
                                   :diagnostic {:suppress [:sema-escaping-with]}}}})

;; here and not in ftplugin/zig, so it is set before the first zig buffer
;; starts zls
; -- https://zigtools.org/zls/configure/
; -- https://zigtools.org/zls/guides/build-on-save/
(vim.lsp.config :zls
                {:settings {:zls {:enable_build_on_save true
                                  :inlay_hints_hide_redundant_param_names true
                                  :inlay_hints_hide_redundant_param_names_last_token true
                                  :warn_style true
                                  :highlight_global_var_declarations true
                                  :build_on_save_args [:-fincremental :-j4]}}})

;; the server from nixbuilds carries its own racket packages. scribble docs
;; are racket too, and K stays the hover instead of neovim's racket ftplugin
;; opening raco docs in a browser
(vim.lsp.config :racket_langserver {:cmd [:racket-langserver]})
(vim.filetype.add {:extension {:scrbl :racket}})
(set vim.g.no_racket_maps true)

;; zls and rust-analyzer mark strings at a higher priority than treesitter,
;; which hides the language injected into a string tagged `// c`, and zls'
;; comments hide the code in a //! header. treesitter colors both already, so
;; theirs go
(fn hide-lsp-overlays []
  (vim.api.nvim_set_hl 0 "@lsp.type.comment.zig" {})
  (vim.api.nvim_set_hl 0 "@lsp.type.string.zig" {})
  (vim.api.nvim_set_hl 0 "@lsp.type.string.rust" {}))

(hide-lsp-overlays)
(vim.api.nvim_create_autocmd :ColorScheme {:callback hide-lsp-overlays})
