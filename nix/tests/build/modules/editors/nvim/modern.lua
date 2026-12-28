-- Run with the generated Neovim configuration.

assert(vim.fn.maparg("<C-y>", "i") == "", "native completion acceptance must remain available")

vim.keymap.set("i", "<F12>", function()
    vim.fn.complete(1, { "alpha", "alpine" })
end, { buffer = true })
local function complete(keys)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
    vim.api.nvim_feedkeys(vim.keycode("ial<F12>" .. keys .. "<Esc>"), "xt", false)
    return vim.fn.getline(1, "$")
end

assert(vim.deep_equal(complete("<Down><Down><Tab>"), { "alpine" }), "Tab must accept the highlighted item")
assert(vim.deep_equal(complete("<Tab><CR>"), { "alpha", "" }), "Tab must accept the first item if none is selected")
assert(vim.deep_equal(complete("<Down><CR>"), { "al", "" }), "Enter must cancel completion and start a new line")

local tab = vim.fn.maparg("<Tab>", "i", false, true).callback
local backtab = vim.fn.maparg("<S-Tab>", "i", false, true).callback
assert(tab() == "<Tab>", "Tab must indent outside completion and snippets")
local active, jump = vim.snippet.active, vim.snippet.jump
local jumped
vim.snippet.active = function(opts)
    return opts.direction == -1
end
vim.snippet.jump = function(direction)
    jumped = direction
end
assert(backtab() == "")
assert(
    vim.wait(1000, function()
        return jumped == -1
    end),
    "snippet navigation must execute"
)
vim.snippet.active, vim.snippet.jump = active, jump

print("Neovim native configuration checks passed")
