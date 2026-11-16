-- Headless Mason warm-up for install/68-nvim.sh.
-- Loads ensure_installed from mason.nvim's lazy plugin opts and installs missing packages.
local function quit()
  vim.cmd("qa!")
end

vim.defer_fn(function()
  local ok_lazy, lazy_cfg = pcall(require, "lazy.core.config")
  if not ok_lazy then
    quit()
    return
  end
  local plugin = lazy_cfg.spec.plugins["mason.nvim"]
  local opts = plugin and plugin.opts or {}
  if type(opts) == "function" then
    opts = opts({}, {}) or {}
  end
  local list = opts.ensure_installed or {}

  local ok_mr, mr = pcall(require, "mason-registry")
  if not ok_mr then
    quit()
    return
  end

  local pending = 0
  local function tick()
    if pending <= 0 then
      quit()
    end
  end

  local function ensure()
    for _, name in ipairs(list) do
      local ok_p, p = pcall(mr.get_package, name)
      if ok_p and p and not p:is_installed() then
        pending = pending + 1
        p:once("install:success", function()
          pending = pending - 1
          tick()
        end)
        p:once("install:failed", function()
          pending = pending - 1
          tick()
        end)
        p:install()
      end
    end
    tick()
  end

  if mr.refresh then
    mr.refresh(ensure)
  else
    ensure()
  end
end, 500)

-- Hard cap so a stuck install cannot hang bootstrap forever.
vim.defer_fn(quit, 600000)
