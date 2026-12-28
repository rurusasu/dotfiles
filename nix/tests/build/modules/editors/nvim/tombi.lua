vim.env.TOMBI_OFFLINE = "true"
vim.lsp.enable("tombi")
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.cmd.cd(root)
vim.fn.writefile({ 'version = 0.16.0"' }, "settings.toml")
vim.cmd.edit("settings.toml")

local function sign()
    return vim.api.nvim_eval_statusline(vim.wo.statuscolumn, { use_statuscol_lnum = 1 }).str
end

assert(
    vim.wait(5000, function()
        return sign():find("E")
    end),
    "syntax error must be visible beside the line number"
)

-- Saving invalid TOML also triggers the formatter's diagnostic notification.
vim.cmd("silent write")
vim.api.nvim_set_current_line('"" = true')
assert(
    vim.wait(5000, function()
        return sign():find("W") and #vim.diagnostic.get(0) == 1
    end),
    "only the current empty-key warning should remain"
)
