-- When the cwd moves between worktrees of the same repo (e.g. Neogit's
-- worktree popup), repoint every open file buffer at the same path in the
-- new worktree, as if the branch had been switched in place.

local function git(dir, ...)
  local out = vim.system({ 'git', '-C', dir, ... }, { text = true }):wait()
  return out.code == 0 and vim.trim(out.stdout) or nil
end

local function repo_info(dir)
  local root = git(dir, 'rev-parse', '--show-toplevel')
  local common = git(dir, 'rev-parse', '--path-format=absolute', '--git-common-dir')
  return root, common
end

local prev_cwd = vim.fn.getcwd()

vim.api.nvim_create_autocmd('DirChanged', {
  group = vim.api.nvim_create_augroup('worktree-follow', { clear = true }),
  callback = function()
    local old_cwd, new_cwd = prev_cwd, vim.fn.getcwd()
    prev_cwd = new_cwd

    local old_root, old_common = repo_info(old_cwd)
    local new_root, new_common = repo_info(new_cwd)
    if not (old_root and new_root) or old_root == new_root or old_common ~= new_common then
      return
    end

    local skipped = {}
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      local name = vim.api.nvim_buf_get_name(buf)
      if vim.bo[buf].buftype == '' and vim.startswith(name, old_root .. '/') then
        local new_name = new_root .. name:sub(#old_root + 1)
        if vim.bo[buf].modified then
          table.insert(skipped, vim.fn.fnamemodify(name, ':.'))
        elseif vim.uv.fs_stat(new_name) then
          local wins = vim.fn.win_findbuf(buf)
          if #wins == 0 then
            vim.bo[vim.fn.bufadd(new_name)].buflisted = true
          end
          for _, win in ipairs(wins) do
            local cursor = vim.api.nvim_win_get_cursor(win)
            vim.api.nvim_win_call(win, function()
              vim.cmd.edit(vim.fn.fnameescape(new_name))
            end)
            pcall(vim.api.nvim_win_set_cursor, win, cursor)
          end
          pcall(vim.api.nvim_buf_delete, buf, {})
        end
        -- ponytail: files missing in the new worktree are left open on the old path.
      end
    end

    if #skipped > 0 then
      vim.notify('Worktree switch: kept unsaved buffers on old tree:\n' .. table.concat(skipped, '\n'), vim.log.levels.WARN)
    end
  end,
})
