-- Git actions: a session per worktree, clone or pull request, and the
-- cleanup of a PR's worktree. Repos live in ~/repos/ORG/REPO as bare clones with a worktree per
-- branch (git_clone_bare), and a session is named REPO/WORKTREE or ORG/REPO.
--
-- The git commands run on the session's machine (helpers.session_exec), the
-- pickers and prompts in the command palette. A cancelled prompt ends the
-- action quietly; a failure raises an error with git's output.

local h = require("helpers")

local CATEGORY = "Custom"

-- Run ARGV (git or another command) on the session's machine and return its
-- output. On failure raises an error with the command's first words and its
-- output.
local function run(argv, opts)
  local out, why = h.session_exec(argv, opts)
  if out == nil then
    -- "git -C /repo fetch: <output>", short enough for a notification
    error(table.concat(argv, " ", 1, math.min(#argv, 4)) .. ": " .. tostring(why), 0)
  end
  return out
end

-- The non-empty lines of S as a list.
local function lines(s)
  local t = {}
  for line in (s or ""):gmatch("[^\n]+") do
    table.insert(t, line)
  end
  return t
end

-- The last component of PATH, ignoring trailing slashes.
local function basename(path)
  -- drop trailing slashes, then keep what follows the last slash
  return path:gsub("/+$", ""):match("([^/]+)$") or path
end

-- PATH relative to DIR, or PATH when outside it.
local function relative(path, dir)
  if dir and path:sub(1, #dir + 1) == dir .. "/" then
    return path:sub(#dir + 2)
  end
  return path
end

-- The home directory on the session's machine.
local function home(ctx)
  local dir = h.block_info(ctx).home
  -- the terminal did not report it: ask the shell there
  if dir == nil then
    dir = run({ "sh", "-c", 'printf %s "$HOME"' })
  end
  return dir
end

-- Show the session labelled LABEL, or create it with CREATE() first. CLIENT
-- is the app to show it in (helpers.select_session).
local function open_session(ctx, label, create, client)
  local id, server = h.session_by_label(ctx, label)
  if id == nil then
    id, server = create(), ctx.server
  end
  h.select_session(ctx, id, server, client)
end

-- "org/repo" for a GitHub URL (https, ssh, git@) or the org/repo shorthand,
-- as _parse_repo_url.fish reads it, or nil.
-- Lua patterns have no alternation, so each prefix is stripped in turn:
-- a scheme (https://, http://, ssh://git@ or git@), then www., then
-- github.com/ or github.com: (the scp-like form of git@github.com:org/repo).
local function parse_repo_url(input)
  -- trim blanks; .- is the shortest match, so trailing blanks stay outside
  local s = input:match("^%s*(.-)%s*$")
  -- n counts the replacements: 1 when the prefix was there
  local rest, n = s:gsub("^https?://", "")
  if n == 0 then
    rest, n = rest:gsub("^ssh://git@", "")
  end
  if n == 0 then
    rest = rest:gsub("^git@", "")
  end
  rest = rest:gsub("^www%.", "")
  local after, github = rest:gsub("^github%.com[/:]", "")
  -- something was stripped, but not github.com: another host
  if github == 0 and rest ~= s then
    return nil
  end
  -- ORG/REPO from letters, digits, _ . -, then anything after
  local org, repo, tail = after:match("^([%w_.-]+)/([%w_.-]+)(.*)$")
  -- what follows must start a path, query or fragment (/pull/1, ?tab=, #readme)
  if org == nil or (tail ~= "" and not tail:match("^[/?#]")) then
    return nil
  end
  -- %. is a literal dot
  repo = repo:gsub("%.git$", "")
  return org .. "/" .. repo
end

-- Clones ----------------------------------------------------------------------

-- The session ORG/REPO, created with a tab that clones the repo
-- (git_clone_bare) and then stays as a shell: in the default branch's
-- worktree, or in ~/repos with the error on screen. The clone runs in the
-- tab, so its progress stays visible.
local function clone_session(ctx, repo)
  open_session(ctx, repo, function()
    local url = "https://github.com/" .. repo
    return h.new_session(ctx, repo, {
      {
        label = "fish",
        cwd = home(ctx) .. "/repos",
        cmd = "git_clone_bare " .. h.quote(url) .. "; exec fish",
      },
    })
  end)
end

-- The GitHub accounts prefix g c offers: the user first, then the orgs.
local GITHUB_USER = "arielschiavoni"
local GITHUB_ORGS = {
  "oneaudi",
  "feature-hub",
  "volkswagen-onehub",
  "accenture-song-naip",
  "anomalyco",
  "ASG-SONG",
}

-- prefix g c: pick a GitHub account, then one of its repos (not forks), and
-- open its session (clone_session).
rex.action({
  name = "clone_repo",
  title = "Git: Clone Repo…",
  category = CATEGORY,
  run = function(ctx)
    local accounts = { GITHUB_USER }
    for _, org in ipairs(GITHUB_ORGS) do
      table.insert(accounts, org)
    end
    local account = rex.ui.pick({ title = "GitHub account", placeholder = "org", items = accounts })
    if account == nil then
      return
    end

    -- gh list-repos (the gh-list-repos extension) takes one token per run, so
    -- it lists one account. The token comes from the gopass mapping git uses
    -- (git-credential-multiaccount) and is set inside fish, so it stays out
    -- of Lua and of the process list. fish -c passes the words after the
    -- command as $argv.
    local scope = account == GITHUB_USER and "-username" or "-orgs"
    local out = run({
      "fish",
      "-c",
      "set -lx GH_TOKEN (git-credential-multiaccount token $argv[1]); and gh list-repos $argv[2] $argv[1] -no-fork",
      account,
      scope,
    }, { timeout = 60 })

    -- Each line: org/repo, then padding and "archived | [topics]" when the
    -- repo has any.
    local items = {}
    for _, line in ipairs(lines(out)) do
      local repo, detail = line:match("^(%S+)%s*(.-)%s*$")
      if repo and #items < 2000 then -- rex.ui.pick's limit
        table.insert(items, { id = repo, title = repo, subtitle = detail ~= "" and detail or nil })
      end
    end
    table.sort(items, function(a, b)
      return a.title:lower() < b.title:lower()
    end)
    local repo = rex.ui.pick({ title = "Repo in " .. account, placeholder = "repo", items = items })
    if repo == nil then
      return
    end
    clone_session(ctx, repo)
  end,
})

-- prefix g C: clone a repo from a pasted URL.
rex.action({
  name = "clone_url",
  title = "Git: Clone Repo from URL…",
  category = CATEGORY,
  run = function(ctx)
    local input = rex.ui.input({
      title = "Clone repo from URL",
      placeholder = "https://github.com/org/repo, git@github.com:org/repo or org/repo",
    })
    if input == nil or input:match("^%s*$") then
      return
    end
    local repo = parse_repo_url(input)
    if repo == nil then
      error("not a GitHub repo: " .. input, 0)
    end
    clone_session(ctx, repo)
  end,
})

-- Worktrees ---------------------------------------------------------------------

-- prefix g w: pick a repo in ~/repos and a base branch, name the new
-- worktree (also its branch), then open the session REPO/NAME with an nvim tab
-- and a fish tab in the worktree, nvim active.
rex.action({
  name = "worktree_session",
  title = "Git: New Worktree Session…",
  category = CATEGORY,
  run = function(ctx)
    local repos = home(ctx) .. "/repos"
    -- the repos: ~/repos/ORG/REPO, exactly two levels down
    local dirs = lines(run({
      "fd",
      ".",
      "--type",
      "d",
      "--min-depth",
      "2",
      "--max-depth",
      "2",
      "--color",
      "never",
      repos,
    }))
    local items = {}
    for _, dir in ipairs(dirs) do
      -- fd ends directories with /
      dir = dir:gsub("/+$", "")
      -- title ORG/REPO: the path after "~/repos/"
      table.insert(items, { id = dir, title = dir:sub(#repos + 2), icon = "folder" })
    end
    table.sort(items, function(a, b)
      return a.title < b.title
    end)
    local repo_dir = rex.ui.pick({ title = "Repo", placeholder = "org/repo", items = items })
    if repo_dir == nil then
      return
    end

    local branches = lines(run({ "git", "-C", repo_dir, "branch", "--format=%(refname:short)" }))
    local base = rex.ui.pick({ title = "Base branch", placeholder = "branch", items = branches })
    if base == nil then
      return
    end

    local name = rex.ui.input({
      title = "Worktree name (also the branch name)",
      placeholder = "feat/short-name",
    })
    if name == nil or name:match("^%s*$") then
      return
    end
    name = name:match("^%s*(.-)%s*$")
    -- reject a name git cannot use as a branch before anything changes
    run({ "git", "check-ref-format", "--branch", name })

    run({ "git", "-C", repo_dir, "fetch", "origin" }, { timeout = 120 })
    run({ "git", "-C", repo_dir, "worktree", "add", name, "-b", name, base }, { timeout = 120 })

    local worktree = repo_dir .. "/" .. name
    local label = basename(repo_dir) .. "/" .. name
    open_session(ctx, label, function()
      return h.new_session(ctx, label, {
        { label = "nvim", cwd = worktree, cmd = "nvim ." },
        { label = "fish", cwd = worktree },
      }, 1)
    end)
  end,
})

-- prefix g x / g X: remove the pane's worktree and its local branch, then
-- kill this session. Refuses the bare repo, main and a detached HEAD, and
-- without force a worktree with uncommitted changes.
rex.action({
  name = "pr_cleanup",
  title = "Git: Clean Up PR Worktree…",
  category = CATEGORY,
  args = { force = "boolean?" },
  run = function(ctx, args)
    local cwd = h.block_info(ctx).cwd
    -- one call, three lines: the repo's git dir (.bare), the worktree's root
    -- and its branch. Fails in the bare repo itself, which has no worktree.
    local out, why = h.session_exec({
      "git",
      "rev-parse",
      "--path-format=absolute",
      "--git-common-dir",
      "--show-toplevel",
      "--abbrev-ref",
      "HEAD",
    }, { cwd = cwd })
    if out == nil then
      why = tostring(why)
      -- git's "fatal: ..." line, without the output before it
      error("not in a git worktree (" .. tostring(cwd) .. "): " .. (why:match("fatal: [^\n]*") or why), 0)
    end
    -- three lines, each one captured
    local git_dir, worktree, branch = out:match("^([^\n]+)\n([^\n]+)\n([^\n]+)$")
    if worktree == nil then
      error("could not read the worktree and branch: " .. out, 0)
    end
    if branch == "HEAD" then
      error("detached HEAD in " .. worktree, 0)
    end
    if branch == "main" then
      error("refusing to remove the main worktree", 0)
    end
    if not args.force then
      -- changes to tracked files, staged or not; untracked files do not count
      local dirty = run({ "git", "status", "--porcelain", "--untracked-files=no" }, { cwd = worktree })
      if dirty ~= "" then
        error("uncommitted changes in " .. worktree .. " (commit or stash them, or use prefix g X)", 0)
      end
    end

    local view = rex.session.view({}) or {}
    local answer = rex.ui.pick({
      -- the worktree relative to the repo: the parent of its git dir
      title = "Remove worktree " .. relative(worktree, git_dir:match("^(.*)/[^/]+$")) .. "?",
      items = {
        { id = "no", title = "No" },
        {
          id = "yes",
          title = "Yes, remove it" .. (args.force and " (force)" or ""),
          subtitle = "branch " .. branch .. ", then kill session " .. (view.label or ctx.session_id),
        },
      },
    })
    if answer ~= "yes" then
      return
    end

    -- git -C the repo's git dir: the worktree's directory goes away
    local remove = { "git", "-C", git_dir, "worktree", "remove" }
    if args.force then
      table.insert(remove, "--force")
    end
    table.insert(remove, worktree)
    run(remove, { timeout = 60 })
    -- On failure the session stays, with the error, for a look before
    -- prefix C-x.
    run({ "git", "-C", git_dir, "branch", "-D", branch })

    local _, err = rex.call("session.destroy", { session_id = ctx.session_id })
    if err ~= nil then
      error(err, 0)
    end
  end,
})

-- Pull requests ------------------------------------------------------------------

-- The command of the tab that waits for WORKTREE, then runs CMD there (fish).
-- The worktree appears once the setup in the first tab has created it; after
-- 10 minutes (a failed setup) the tab gives up and stays as a shell.
local function after_worktree(worktree, cmd)
  local wt = h.quote(worktree)
  return table.concat({
    "if not test -e " .. wt .. "/.git; echo 'Waiting for the worktree (see the nvim tab)...'; end",
    -- 1200 checks, half a second apart
    "for i in (seq 1200); test -e " .. wt .. "/.git; and break; sleep 0.5; end",
    "cd " .. wt .. "; and " .. cmd,
    "exec fish",
  }, "; ")
end

-- gh-dash d (diff) and c (code review), see config/gh-dash: open the PR in the
-- session REPO/PR_BRANCH, backed by the worktree PR_BRANCH (slashes as _).
-- An open session is reused. The first tab runs _gh_pr_review_window, which
-- creates the worktree and then opens nvim (review: the worktree; diff:
-- Diffview against the base). A review adds a tuicr tab, the active one.
-- gh-dash waits for the command, so the action only checks the repo and
-- creates the session; the git work runs in the tab, where it stays visible.
rex.action({
  name = "gh_pr_review",
  title = "Git: Open PR Session",
  category = CATEGORY,
  args = {
    mode = "string?",
    repo = "string",
    pr = "string",
    branch = "string",
    base = "string",
    path = "string",
    client = "string?",
  },
  run = function(ctx, args)
    local mode = args.mode or "diff"
    -- a function replacement, so a % in the home directory stays literal
    local repo_path = args.path:gsub("^~", function()
      return home(ctx)
    end)
    if h.session_exec({ "test", "-d", repo_path .. "/main" }) == nil then
      error(repo_path .. "/main not found; is " .. args.repo .. " cloned (git_clone_bare)?", 0)
    end

    local wt_name = args.pr .. "_" .. (args.branch:gsub("/", "_"))
    local worktree = repo_path .. "/" .. wt_name
    local label = basename(args.repo) .. "/" .. wt_name
    -- client="" when gh-dash runs outside a popup that set REX_CLIENT
    local client = args.client ~= "" and args.client or nil

    open_session(ctx, label, function()
      -- the inputs of _gh_pr_review_window, as exported variables
      local vars = {
        { "GH_PR_REPO", args.repo },
        { "GH_PR_NUMBER", args.pr },
        { "GH_PR_BRANCH", args.branch },
        { "GH_PR_BASE", args.base },
        { "GH_PR_REPO_PATH", repo_path },
        { "GH_PR_WORKTREE", worktree },
        { "GH_PR_MODE", mode },
      }
      local setup = {}
      for _, v in ipairs(vars) do
        table.insert(setup, "set -lx " .. v[1] .. " " .. h.quote(v[2]))
      end
      table.insert(setup, "_gh_pr_review_window")

      local windows = {
        { label = "nvim", title = "nvim", cwd = repo_path, cmd = table.concat(setup, "; ") },
      }
      if mode == "review" then
        table.insert(windows, {
          label = "tuicr",
          title = "tuicr",
          cwd = repo_path,
          cmd = after_worktree(worktree, "tuicr pr " .. h.quote(args.repo .. "#" .. args.pr)),
        })
      end
      return h.new_session(ctx, label, windows)
    end, client)
  end,
})

-- For tests: rex do with this file on package.path.
return { parse_repo_url = parse_repo_url }
