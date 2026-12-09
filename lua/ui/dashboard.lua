-- Startside med logo og snarveier. Vises bare når KevinVim åpnes uten fil eller mappe.
local M = {}

function M.setup()
	local tree = vim.fn.readfile(vim.fs.joinpath(vim.fn.stdpath("config"), "assets/logo_2.txt"))
	vim.api.nvim_create_autocmd("VimEnter", {
		once = true,
		callback = function()
			if
				vim.fn.argc() ~= 0
				or vim.fn.line2byte("$") ~= -1
				or vim.bo.buftype ~= ""
				or vim.api.nvim_buf_get_name(0) ~= ""
			then
				return
			end

			local buf = vim.api.nvim_get_current_buf()
			vim.bo[buf].buftype = "nofile"
			vim.bo[buf].bufhidden = "wipe"
			vim.bo[buf].swapfile = false
			vim.bo[buf].filetype = "kevinvim-dashboard"
			local previous_window_options = {
				number = vim.wo.number,
				relativenumber = vim.wo.relativenumber,
				signcolumn = vim.wo.signcolumn,
				cursorline = vim.wo.cursorline,
			}
			vim.api.nvim_create_autocmd("BufWinLeave", {
				buffer = buf,
				once = true,
				callback = function()
					for option, value in pairs(previous_window_options) do
						vim.wo[option] = value
					end
				end,
			})
			vim.wo.number = false
			vim.wo.relativenumber = false
			vim.wo.signcolumn = "no"
			vim.wo.cursorline = false

			local shortcuts = {
				{ icon = "", label = "File explorer", key = "e", action = function() require('ui.left_panel').files() end },
				{
					icon = "\u{f015}",
					label = "Home directory",
					key = "h",
					action = function() require('ui.left_panel').files(vim.fn.expand("~")) end,
				},
				{ icon = "\u{f002}", label = "Search", key = "s", action = function() require('ui.search').open('files') end },
				{ icon = "", label = "New file", key = "n", action = "<cmd>enew<cr>" },
				{
					icon = "",
					label = "Config",
					key = "c",
					action = function()
						vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(vim.fn.stdpath("config"), "init.lua")))
					end,
				},
				{ icon = "", label = "Quit", key = "q", action = "<cmd>quit<cr>" },
			}
			local width_of = vim.fn.strdisplaywidth
			local icon_width, label_width = 0, 0
			for _, item in ipairs(shortcuts) do
				icon_width = math.max(icon_width, width_of(item.icon))
				label_width = math.max(label_width, width_of(item.label))
			end
			local menu = {}
			for _, item in ipairs(shortcuts) do
				local icon_gap = string.rep(" ", icon_width - width_of(item.icon) + 2)
				local key_gap = string.rep(" ", label_width - width_of(item.label) + 3)
				table.insert(menu, item.icon .. icon_gap .. item.label .. key_gap .. "[" .. item.key .. "]")
				vim.keymap.set("n", item.key, item.action, { buffer = buf, silent = true, desc = item.label })
			end
			local menu_width = width_of(menu[1])
			local tree_width = vim.fn.max(vim.tbl_map(width_of, tree))

			local function render()
				if not vim.api.nvim_buf_is_valid(buf) or vim.api.nvim_get_current_buf() ~= buf then
					return
				end
				local height = vim.api.nvim_win_get_height(0)
				local width = vim.api.nvim_win_get_width(0)
				local top = math.max(0, math.floor((height - #tree - 1 - #menu) / 2))
				local lines = vim.fn["repeat"]({ "" }, top)
				local logo_start = #lines
				local tree_indent = string.rep(" ", math.max(0, math.floor((width - tree_width) / 2)))
				local menu_indent = string.rep(" ", math.max(0, math.floor((width - menu_width) / 2)))
				for _, line in ipairs(tree) do
					table.insert(lines, tree_indent .. line)
				end
				table.insert(lines, "")
				for _, line in ipairs(menu) do
					table.insert(lines, menu_indent .. line)
				end
				vim.bo[buf].modifiable = true
				vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
				local ns = vim.api.nvim_create_namespace("kevinvim-dashboard")
				vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
				for i = logo_start, logo_start + #tree - 1 do
					vim.api.nvim_buf_set_extmark(
						buf,
						ns,
						i,
						0,
						{ end_row = i + 1, hl_group = "String", hl_eol = false }
					)
				end
				vim.bo[buf].modifiable = false
			end

			vim.api.nvim_create_autocmd("VimResized", { buffer = buf, callback = render })
			render()
		end,
	})
end

return M
