# insitu
Neovim plugin to accelerate coding while in complete control.

The point is to accelerate coding using agents while remaining in complete control. This is achieved by not abstracting the coding process with a chat interface. Use keybinds to launch agents to write directly where you are looking, while retaining context of the entire codebase.

Inspired by [99](https://github.com/ThePrimeagen/99) by ThePrimeagen.

## Requirements
- Neovim >= 0.10
- An [ACP](https://agentclientprotocol.com/get-started/introduction) agent, default [OpenCode](https://github.com/anomalyco/opencode)

Verify with `:checkhealth insitu`.

## Install
lazy.nvim / LazyVim:

```lua
{ "kthaisociety/insitu", opts = {} }
```

vim.pack:

```lua
vim.pack.add({ "https://github.com/kthaisociety/insitu" })
require("insitu").setup()
```

## Configuration
Defaults:

```lua
{
  harness = "opencode",
  model = "opencode/deepseek-v4.1-flash-free", -- nil uses the harness default
  effort = "high", -- nil uses the model default
  animations = true,
  indicator_order = "created", -- or "id"
  show_task_status = true,
  task_body_lines = 1, -- lines of the answer shown inline, 1 to 4
  hints = true,
  keymaps = true, -- false to map require("insitu.ops") yourself
  commands = true, -- false to skip the :Insitu commands
}
```

Any other ACP agent works as a `harness` table:

```lua
harness = {
  cmd = { "claude-agent-acp" },
  modes = { read = "plan", write = "default" }, -- the agent's mode ids
}
```

## Keymaps
| Keys | Action |
|------|--------|
| `<leader>a` | Ask an agent |
| `<leader>an` | New agent |
| `{n}<leader>as` | Select agent `n` |
| `{n}<leader>ac` | Select agent `n` |
| `{n}<leader>aD` | Delete agent `n` |
| `<leader>ar` | Replace selection or line |
| `<leader>ai` | Implement selection or line as prompt |
| `<leader>air` | Implement and cut the prompt |
| `<leader>ax` | Explain, again to open a float |
| `<leader>ah` | Show the selected agent's prompts and answers |
| `<C-c>` | Cancel agent under cursor |

See `:help insitu`.

# Development

## Setup

    brew install lua stylua selene nvim opencode
    git config core.hooksPath .githooks

## Workflow
Pre-commit hook checks formatting and lint.

    # format
    stylua .

    # lint
    selene .
