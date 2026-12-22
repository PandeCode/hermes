if vim.g.started_by_firenvim ~= true then
	return
end

-- read by firenvim#run, which the browser calls after startup. <C-e> opens the
-- editor anywhere; typst.app's editor (CodeMirror 6) opens on its own. the
-- patterns are javascript regexes on the full url, and every match is merged
-- in priority order. cmdline neovim keeps firenvim off ext_cmdline and
-- ext_messages, which noice wants for itself
vim.g.firenvim_config = {
	globalSettings = vim.empty_dict(),
	localSettings = {
		[".*"] = { takeover = "never", cmdline = "neovim", priority = 0 },
		["^https://typst\\.app/project/"] = {
			takeover = "always",
			selector = ".cm-content",
			-- the .typ is what gives the buffer the typst filetype and tinymist
			filename = "{hostname}_{pathname%32}.typ",
			priority = 1,
		},
		-- the lean game server's editor mode is a plain textarea; the
		-- typewriter's one line inputs (rows=1) keep the page's own handling
		["^https://adam\\.math\\.hhu\\.de/"] = {
			takeover = "always",
			selector = 'textarea:not([rows="1"])',
			filename = "{hostname}_{timestamp}.lean",
			priority = 1,
		},
		["^https://www\\.shadertoy\\.com/(view|new)"] = {
			takeover = "always",
			selector = ".cm-content",
			filename = "{hostname}_{pathname%32}.glsl",
			priority = 1,
		},
		-- the repl, not the small editors in the docs
		["^https://strudel\\.cc/([?#]|$)"] = {
			takeover = "always",
			selector = ".cm-content",
			filename = "{hostname}_{timestamp}.js",
			priority = 1,
		},
	},
}

-- an opt plugin, the browser runs nvim -c "call firenvim#run()"
vim.cmd.packadd("firenvim")

vim.o.cmdheight = 0
vim.o.tabline = ""
vim.o.showtabline = 0
vim.o.statusline = ""
vim.o.laststatus = 0

-- firenvim sends the buffer to the page on write, so these buffers write a
-- moment after each change: typst.app's preview and the lean game's goals
-- follow the typing. the autosaving flag keeps format on save and the
-- trailing space trim from rewriting the text while typing
local sync_ms = 300
local timer = vim.uv.new_timer()

local function sync(buf)
	if not vim.api.nvim_buf_is_valid(buf) or not vim.bo[buf].modified then
		return
	end
	vim.b[buf].autosaving = true
	vim.api.nvim_buf_call(buf, function()
		vim.cmd("silent! write")
	end)
	vim.b[buf].autosaving = nil
end

local function sync_changes(buf)
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
		buffer = buf,
		callback = function()
			timer:stop()
			timer:start(
				sync_ms,
				0,
				vim.schedule_wrap(function()
					sync(buf)
				end)
			)
		end,
	})
end

vim.api.nvim_create_autocmd("FileType", {
	pattern = { "typst", "lean" },
	callback = function(args)
		sync_changes(args.buf)
	end,
})

-- for pages that put other code into the same editor, which nothing tells nvim
-- about: the frame writes and closes when it loses the focus, before a click on
-- the page lands, and the next click into the code opens what is there then.
-- keys are the page's own, by the key nvim gets
local function share_editor(buf, keys)
	sync_changes(buf)

	local focused = true
	-- firenvim drops the focus and takes it back while the frame opens and
	-- after each write, so until then losing it can mean nothing
	local settled = vim.uv.now() + 1000

	local function on(event, callback)
		-- nested, so that the write in FocusLost sets off firenvim's own
		vim.api.nvim_create_autocmd(event, {
			buffer = buf,
			nested = true,
			callback = callback,
		})
	end
	on("BufWritePost", function()
		settled = vim.uv.now() + 200
	end)
	on("FocusGained", function()
		focused = true
	end)
	on("FocusLost", function()
		focused = false
		local unsure = vim.uv.now() < settled
		sync(buf)
		-- the page needs a moment to take the text before the frame is gone
		vim.defer_fn(function()
			if not (unsure and focused) then
				vim.cmd("qall!")
			end
		end, 50)
	end)

	for key, page_key in pairs(keys) do
		vim.keymap.set({ "n", "i" }, key, function()
			sync(buf)
			vim.fn["firenvim#press_keys"](page_key)
		end, { buffer = buf, desc = "Press " .. page_key .. " on the page" })
	end
end

-- a shader's tabs (Common, Buffer A, Image, ...) share the editor
vim.api.nvim_create_autocmd("BufReadPost", {
	pattern = "www.shadertoy.com_*",
	callback = function(args)
		-- glslc wants a whole program, shadertoy adds main and iTime itself
		require("null-ls").disable({ name = "glslc" })
		-- compile
		share_editor(args.buf, { ["<M-CR>"] = "<A-CR>" })
	end,
})

-- a click in the patterns panel loads that pattern into the editor
vim.api.nvim_create_autocmd("BufReadPost", {
	pattern = "strudel.cc_*",
	callback = function(args)
		-- play and stop
		share_editor(args.buf, {
			["<C-CR>"] = "<C-CR>",
			["<M-CR>"] = "<C-CR>",
			["<C-.>"] = "<C-.>",
			["<M-.>"] = "<C-.>",
		})
	end,
})
