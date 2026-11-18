-- Headless treesitter parser install for install/68-nvim.sh.
-- Installs every parser LazyVim + our treesitter.lua ask for and WAITS for the
-- compiles (quitting early aborts them, which left parsers like `latex` missing).
local ok_lazy, lazy_cfg = pcall(require, "lazy.core.config")
if not ok_lazy then
  vim.cmd("qa!")
  return
end
local plugin = lazy_cfg.spec.plugins["nvim-treesitter"]
local opts = plugin and plugin.opts or {}
if type(opts) == "function" then
  local t = { ensure_installed = {} }
  opts = opts(plugin, t) or t
end
local list = opts.ensure_installed or {}
if #list == 0 then
  vim.cmd("qa!")
  return
end
local ok, ts = pcall(require, "nvim-treesitter")
if ok and ts.install then
  pcall(function()
    ts.install(list):wait(600000)
  end)
end
vim.cmd("qa!")
