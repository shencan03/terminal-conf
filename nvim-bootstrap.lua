-- Run headless by install.sh, after `:Lazy! restore`:
--   nvim --headless "+Lazy! restore" "+luafile nvim-bootstrap.lua"
-- LazyVim installs treesitter parsers and Mason tools (LSP servers, formatters)
-- in the background. Quitting right after the restore aborts those installs,
-- so this loads the plugins that start them and waits until they are done.
-- Exits 0 on success, 1 if anything is missing.

local TIMEOUT = 20 * 60 * 1000
local failed = false

local function say(msg)
  io.stdout:write("\n" .. msg .. "\n")
end

-- Load the plugins whose config starts installs; nvim-lspconfig's LazyVim
-- config is what hands the LSP servers to mason-lspconfig.
require("lazy").load({ plugins = { "nvim-treesitter", "mason.nvim", "nvim-lspconfig" } })

-- ---------------------------------------------------------------- treesitter
local ts_want = LazyVim.opts("nvim-treesitter").ensure_installed or {}
say("Installing treesitter parsers: " .. table.concat(ts_want, " "))
-- Safe to run alongside LazyVim's own install: languages already being
-- installed are waited on, not installed twice.
local ok, res = require("nvim-treesitter").install(ts_want):pwait(TIMEOUT)
if not ok or not res then
  local have = {}
  for _, lang in ipairs(require("nvim-treesitter").get_installed("parsers")) do
    have[lang] = true
  end
  local missing = vim.tbl_filter(function(lang)
    return not have[lang]
  end, ts_want)
  say("treesitter: missing parsers: " .. table.concat(missing, " ") .. (ok and "" or (" (" .. tostring(res) .. ")")))
  failed = true
end

-- ---------------------------------------------------------------- mason
local mr = require("mason-registry")
local mason_want = vim.deepcopy(LazyVim.opts("mason.nvim").ensure_installed or {})
local mlsp_ok, mappings = pcall(require, "mason-lspconfig.mappings")
if mlsp_ok then
  local to_pkg = mappings.get_mason_map().lspconfig_to_package
  for _, server in ipairs(LazyVim.opts("mason-lspconfig.nvim").ensure_installed or {}) do
    table.insert(mason_want, to_pkg[server] or server)
  end
  -- servers LazyVim enabled with `mason = true` (the default) in nvim-lspconfig opts
  for server, sopts in pairs(LazyVim.opts("nvim-lspconfig").servers or {}) do
    if to_pkg[server] and type(sopts) == "table" and sopts.enabled ~= false and sopts.mason ~= false then
      table.insert(mason_want, to_pkg[server])
    end
  end
end
mason_want = vim.fn.uniq(vim.fn.sort(mason_want))
say("Installing Mason packages: " .. table.concat(mason_want, " "))

-- The registry refreshes asynchronously before installs begin; start any
-- package nobody has started yet, then wait for all of them.
local refreshed = false
mr.refresh(function()
  refreshed = true
end)
vim.wait(TIMEOUT, function()
  return refreshed
end, 200)

local function settled()
  for _, name in ipairs(mason_want) do
    local has, pkg = pcall(mr.get_package, name)
    if has then
      if pkg:is_installing() then
        return false
      elseif not pkg:is_installed() and not pkg.__bootstrap_tried then
        pkg.__bootstrap_tried = true
        pcall(pkg.install, pkg)
        return false
      end
    end
  end
  return true
end
vim.wait(TIMEOUT, settled, 500)

local missing = vim.tbl_filter(function(name)
  return not mr.is_installed(name)
end, mason_want)
if #missing > 0 then
  say("mason: not installed: " .. table.concat(missing, " ") .. " (see :Mason / ~/.local/state/nvim/mason.log)")
  failed = true
end

vim.cmd(failed and "cquit 1" or "qall!")
