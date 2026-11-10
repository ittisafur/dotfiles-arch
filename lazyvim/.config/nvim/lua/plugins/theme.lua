-- Portable theme: prefer Omarchy live theme when present, else tokyonight.
-- (Previously this path was a symlink to an Omarchy-only absolute path, which
-- breaks on WSL.)
local omarchy = vim.fn.expand("~/.local/state/omarchy/current/theme/neovim.lua")
if (vim.uv or vim.loop).fs_stat(omarchy) then
  local ok, spec = pcall(dofile, omarchy)
  if ok and type(spec) == "table" then
    return spec
  end
end

return {
  {
    "folke/tokyonight.nvim",
    priority = 1000,
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "tokyonight-night",
    },
  },
}
