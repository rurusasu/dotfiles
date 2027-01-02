-- Run with the generated Neovim configuration.

for _, name in ipairs({ "html", "cssls", "jsonls" }) do
    local cmd = vim.lsp.config[name].cmd
    assert(
        type(cmd) == "table" and vim.startswith(cmd[1], "/nix/store/") and vim.fn.executable(cmd[1]) == 1,
        name .. " must start the Nix executable independently of the project"
    )
end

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

vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alpha", "al" })
vim.api.nvim_win_set_cursor(0, { 2, 0 })
vim.api.nvim_feedkeys(vim.keycode("A<Tab><Tab><Esc>"), "xt", false)
assert(vim.api.nvim_get_current_line() == "alpha", "without an LSP, Tab must offer local words and then accept")
vim.api.nvim_feedkeys(vim.keycode("0i<Tab><Esc>"), "xt", false)
assert(vim.api.nvim_get_current_line():match("^%s+alpha$"), "Tab at the start of the line must still indent")

local backtab = vim.fn.maparg("<S-Tab>", "i", false, true).callback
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

local database = vim.fn.tempname() .. ".sqlite3"
assert(vim.system({ "sqlite3", database, "CREATE TABLE items (id INTEGER);" }):wait().code == 0)
local url = vim.fn["db#resolve"]("sqlite:" .. database .. "?mode=ro")
local command = vim.fn["db#adapter#dispatch"](url, "command")
local read = vim.system(command, { stdin = "SELECT count(*) FROM items;" }):wait()
assert(read.code == 0 and vim.trim(read.stdout) == "0", "Dadbod must open the selected SQLite file")
local write = vim.system(command, { stdin = "INSERT INTO items VALUES (1);" }):wait()
assert(write.code ~= 0 and write.stderr:find("readonly"), "Dadbod must honor SQLite mode=ro")

print("Neovim native configuration checks passed")
