require("config.remote_clipboard").setup()
-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

local opt = vim.opt

-- Leader key (yours is ",")
vim.g.mapleader = ","
vim.g.maplocalleader = ","

-- Line numbers & wrapping (from your config)
opt.relativenumber = false
opt.numberwidth = 6
opt.wrap = true

-- Mouse support
opt.mouse = "a"

-- Buffer handling
opt.hidden = true

-- Neo-tree opens via Lua nvim_cmd. A leftover swap file raises E325 ATTENTION,
-- which becomes E5108 instead of the interactive recover dialog.
opt.shortmess:append({ A = true })

-- Folding (your preference: indent-based)
opt.foldmethod = "indent"
opt.foldlevelstart = 99
opt.foldenable = true

-- Tabs/Indentation (PSR-12 for PHP)
opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2

-- Format on save
vim.g.autoformat = true
