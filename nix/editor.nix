# builds hermes: neovim wrapped with my plugins, this config and the tools of
# one profile from nixbuilds' toolsets
{
  pkgs,
  neovim,
  # nixpkgs' source as a string, interpolating pkgs.path would copy it again
  nixpkgs-src,
  src,
}:

let
  inherit (pkgs) lib;

  eagerPlugins = with pkgs.vimPlugins; [
    lz-n
    mini-nvim
    ccc-nvim
    snacks-nvim

    nvim-lspconfig
    none-ls-nvim
    plenary-nvim

    nvim-treesitter.withAllGrammars
    nvim-treesitter-context
    nvim-treesitter-textobjects

    rainbow-delimiters-nvim

    nvim-notify
    nui-nvim
    noice-nvim

    blink-cmp

    friendly-snippets
    gitsigns-nvim
    parinfer-rust

    oil-nvim

    vim-abolish # tpope is the og goat
    vim-eunuch
  ];

  # installed under opt, fnl/plugins.fnl and fnl/dap.fnl tell lz.n when to
  # packadd each one
  lazyPlugins = with pkgs.vimPlugins; [
    zig-vim

    # agda-mode, its binary comes from nixbuilds
    cornelis

    nvim-dap

    nvim-dap-view

    nvim-dap-virtual-text

    neogen

    vim-visual-multi
    vim-wordmotion
    vim-sleuth

    rustaceanvim

    firenvim

    conjure
    refactoring-nvim
  ];

  diagramTools = with pkgs; [
    d2
    graphviz
    svgbob
    typst
    wavedrom-rs
  ];

  # what <leader>mr builds a pdf from markdown with, typst comes from above
  pdfTools = with pkgs; [
    pandoc
  ];

  rustEnv = [
    "--set"
    "RUST_SRC_PATH"
    "${pkgs.rust.packages.stable.rustPlatform.rustLibSrc}"
  ];

  webEnv = [
    "--set"
    "VSCODE_FIREFOX_DEBUG"
    "${pkgs.vscode-extensions.firefox-devtools.vscode-firefox-debug}/share/vscode/extensions/firefox-devtools.vscode-firefox-debug"
  ];

  # extra environment per profile, on top of the profile's tools
  profileEnv = {
    # keep-sorted start
    full = rustEnv ++ webEnv;
    rust = rustEnv;
    web = webEnv;
    # keep-sorted end
  };

  mkEditor =
    {
      # one of the profiles in nixbuilds' toolsets
      profile ? "full",
      # nix expressions nixd evaluates for option completion
      nixd ? { },
    }:
    pkgs.wrapNeovimUnstable neovim {
      plugins =
        eagerPlugins
        ++ map (plugin: {
          inherit plugin;
          optional = true;
        }) lazyPlugins;
      # put on package.path by the rc, so LUA_PATH stays untouched
      extraLuaPackages = p: [ p.fennel ];
      viAlias = true;
      vimAlias = true;

      wrapperArgs = [
        "--set"
        "NVIM_APPNAME"
        "hermes"
        "--prefix"
        "PATH"
        ":"
        (lib.strings.makeBinPath pkgs.toolsets.profiles.${profile})
        # last so a project's own typst or pandoc wins
        "--suffix"
        "PATH"
        ":"
        (lib.strings.makeBinPath (diagramTools ++ pdfTools))
      ]
      ++ profileEnv.${profile} or [ ];

      # VIMINIT is only read at startup, and a :terminal child would inherit it
      luaRcContent = ''
        vim.env.VIMINIT = nil

        vim.opt.runtimepath:prepend([[${src}]])
        vim.opt.runtimepath:append([[${src}/after]])

        vim.g.nix_nixd_nixpkgs = "import ${nixpkgs-src} {}"
        ${lib.strings.optionalString (nixd ? nixos) "vim.g.nix_nixd_nixos_options = [[${nixd.nixos}]]"}
        ${lib.strings.optionalString (
          nixd ? home-manager
        ) "vim.g.nix_nixd_home_manager_options = [[${nixd.home-manager}]]"}

        dofile([[${src}/init.lua]])
      '';
    };
in

lib.customisation.makeOverridable mkEditor { }
