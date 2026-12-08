# `source ~/.zshrc` errors on a fresh machine (antigen missing, bash syntax errors)

Symptom: on a freshly provisioned machine (first seen on a new WSL install,
2026-12-08), `source ~/.zshrc` prints a wall of errors like:

```
-bash: /home/phucvd/.antigen.zsh: No such file or directory
antigen: command not found
Command 'setopt' not found, did you mean: ...
-bash: ${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh: bad substitution
-bash: local: can only be used in a function
-bash: builtin: setopt: not a shell builtin
-bash: /home/phucvd/.p10k.zsh: line 21: syntax error near unexpected token `)'
```

Two independent problems were behind it, and either one can show up alone.

---

## Triage

```bash
# 1. Which shell is reading the file? (the "-bash:" prefix above is the tell)
getent passwd "$USER" | cut -d: -f7

# 2. Are the zsh plugins actually in YOUR home?
ls -d ~/.oh-my-zsh ~/.antigen.zsh

# 3. Did something run as root and leave root-owned files in ~?
find ~ -maxdepth 1 -user root
ls -l ~/.dotfiles/.install_state
```

| Output | Cause |
|---|---|
| (1) prints `/bin/bash`, errors start with `-bash:` | [A: zsh config sourced from bash](#a-zsh-config-sourced-from-bash) |
| (2) missing **and** `.install_state` lists `custome_zsh` | [B: install.sh was run with sudo](#b-installsh-was-run-with-sudo) |
| (3) lists `.zshrc`, `.p10k.zsh`, `.local`, ... owned by root | B as well |

---

## A: zsh config sourced from bash

`.zshrc` and `.p10k.zsh` use zsh-only syntax (`setopt`, `${(%):-%n}`, anonymous
functions `() { ... }`). Bash cannot parse them; every error after the antigen
ones is just bash choking on zsh.

**Fix:** don't `source ~/.zshrc` from bash. Make zsh the login shell and start it:

```bash
chsh -s "$(which zsh)"
exec zsh
```

On WSL, `chsh` takes effect for new `wsl` sessions; close and reopen the terminal.

## B: install.sh was run with sudo

Under `sudo`, `$HOME` is `/root`. So `custome_zsh.sh`, `miniconda.sh`, `uv.sh`,
etc. installed into `/root`, yet `.install_state` marked them done, so a normal
re-run skips them. Stow still targeted the real home (it links into the parent
of `~/.dotfiles`), leaving root-owned symlinks there.

`install.sh` now refuses to run as root (`refuse_root`), so this should not
recur, but a machine provisioned before that guard needs cleaning up:

```bash
cd ~/.dotfiles

# take back ownership of everything root left in ~ (symlinks included: -h)
find ~ -user root -exec sudo chown -h "$USER:$USER" {} +

# forget steps that "completed" into /root
sudo rm -f .install_state .install_errors .install.log

# re-run as yourself; it calls sudo per step where needed
bash scripts/install.sh

# optional: remove the copies installed in the wrong place
sudo rm -rf /root/.oh-my-zsh /root/.antigen.zsh /root/.antigen /root/miniconda3
```

**Verify:** `ls -d ~/.oh-my-zsh ~/.antigen.zsh` both exist, and `exec zsh` starts
with the p10k prompt and no errors.

---

## Lessons learned

- The `-bash:` prefix on each error line says which shell is reading the file.
  Check that before debugging the config itself.
- `.install_state` records that a step *ran*, not *where* it installed. A step
  that ran as the wrong user looks complete and gets skipped forever.
- Root-owned symlinks in `~` (`ls -l ~/.zshrc` showing `root root`) are the
  quickest sign that the installer ran under sudo.
