-- Run through the configured Nixvim package with real ty, Ruff and TypeScript 7 on PATH.
local ts_server = "tsc"
local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".py")
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "answer=42", "print(answer)" })
vim.bo.filetype = "python"
assert(
    vim.wait(15000, function()
        local clients = vim.lsp.get_clients({ bufnr = buf })
        local names = {}
        for _, client in ipairs(clients) do
            if client.initialized then
                names[client.name] = true
            end
        end
        return names.ty and names.ruff
    end, 50),
    "real ty and ruff must attach"
)
local ruff = vim.lsp.get_clients({ bufnr = buf, name = "ruff" })[1]
assert(ruff.server_capabilities.hoverProvider == false)
assert(
    vim.wait(5000, function()
        return ruff:supports_method("textDocument/formatting", buf)
    end, 20),
    "Ruff must register formatting"
)
vim.api.nvim_exec_autocmds("BufWritePre", { buffer = buf })
assert(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "answer = 42", "Ruff save formatting must run")
local tsbuf = vim.api.nvim_create_buf(true, false)
vim.api.nvim_set_current_buf(tsbuf)
vim.api.nvim_buf_set_name(tsbuf, vim.fn.tempname() .. ".ts")
vim.api.nvim_buf_set_lines(tsbuf, 0, -1, false, { "const answer: number = 42;", "" })
vim.bo.filetype = "typescript"
assert(
    vim.wait(15000, function()
        local clients = vim.lsp.get_clients({ bufnr = tsbuf, name = ts_server })
        return clients[1] and clients[1].initialized
    end, 50),
    "selected TypeScript LSP must attach: " .. ts_server
)
local other_server = "ts_ls"
assert(#vim.lsp.get_clients({ bufnr = tsbuf, name = other_server }) == 0, "TypeScript servers must not attach twice")
-- Let the language server respond while still in insert mode.
vim.api.nvim_win_set_cursor(0, { 2, 0 })
local suggested
vim.keymap.set("i", "<F12>", function()
    suggested = vim.wait(10000, function()
        if vim.fn.pumvisible() == 0 then
            return false
        end
        for _, item in ipairs(vim.fn.complete_info({ "items" }).items) do
            if item.abbr == "answer" then
                return true
            end
        end
    end, 20)
end, { buffer = tsbuf })
vim.api.nvim_feedkeys(vim.keycode("iansw<F12><Esc>"), "xt", false)
assert(suggested, "typing a TypeScript identifier must open LSP completion")
suggested = false
vim.api.nvim_feedkeys(vim.keycode("A<Tab><F12><Esc>"), "xt", false)
assert(suggested and vim.api.nvim_get_current_line() == "answ", "Tab must reopen LSP completion without inserting text")
for _, client in ipairs(vim.lsp.get_clients()) do
    client:stop()
end
-- The TypeScript server currently reports exit 1 even with upstream-only configuration.
-- Do not hide that warning: this test proves requests and termination, not a
-- zero server exit code. See docs/chezmoi/neovim.md for the isolated probe.
assert(
    vim.wait(5000, function()
        return #vim.lsp.get_clients() == 0
    end, 20),
    "language servers must shut down"
)
print("Real ty/ruff formatting and " .. ts_server .. " attach/completion passed")
