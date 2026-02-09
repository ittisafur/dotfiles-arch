-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local map = vim.keymap.set
local opts = { noremap = true, silent = true }

-- Exit insert mode with JK (your mapping)
map("i", "jk", "<ESC>", opts)

-- Codi nvim (your mapping)
map("n", "ce", ":CodiExpand<CR>", opts)

-- Telescope find files (your Ctrl+F mapping)
map("n", "<C-f>", "<cmd>Telescope find_files<cr>", opts)
