#!/bin/bash
set -euo pipefail

# Oh My ZSH
OMZ_DIR="${HOME}/.oh-my-zsh"
if [ ! -d "$OMZ_DIR" ]; then
    echo "Installing oh-my-zsh..."
    # KEEP_ZSHRC=yes: install.sh stows ~/.zshrc *before* running program
    # scripts, and without this the oh-my-zsh installer renames that symlink to
    # ~/.zshrc.pre-oh-my-zsh and writes its stock template (robbyrussell theme,
    # no antigen, no p10k) in its place.
    RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
else
    echo "Already installed: oh-my-zsh"
fi

# Repair a machine already hit by the above: the stowed symlink was moved
# aside and a regular file put in its place. The regular file is the installer's
# template, so restoring the symlink over it loses nothing of ours.
ZSHRC_BACKUP="${HOME}/.zshrc.pre-oh-my-zsh"
if [ -L "$ZSHRC_BACKUP" ] && [ -f "${HOME}/.zshrc" ] && [ ! -L "${HOME}/.zshrc" ]; then
    echo "Restoring stowed ~/.zshrc (replaced by the oh-my-zsh installer)..."
    mv -f "$ZSHRC_BACKUP" "${HOME}/.zshrc"
fi

# Antigen (git.io is shut down — use direct GitHub URL)
if [ ! -f "${HOME}/.antigen.zsh" ]; then
    echo "Installing Antigen..."
    curl -fsSL https://raw.githubusercontent.com/zsh-users/antigen/master/bin/antigen.zsh > "${HOME}/.antigen.zsh"
else
    echo "Already installed: ~/.antigen.zsh"
fi

# Powerlevel10k theme
P10K_DIR="${HOME}/.oh-my-zsh/custom/themes/powerlevel10k"
if [ ! -d "$P10K_DIR" ]; then
    echo "Installing powerlevel10k..."
    git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K_DIR"
else
    echo "Already installed: powerlevel10k"
fi

# Create oh-my-zsh completions cache dir used by the docker plugin
# https://github.com/ohmyzsh/ohmyzsh/issues/11866 (current oh-my-zsh also
# creates it itself; kept for older checkouts).
mkdir -p "${HOME}/.oh-my-zsh/cache/completions"

# This script used to pre-create the same cache dir inside antigen's copy of
# oh-my-zsh. That made antigen believe the bundle was already cloned, so it
# never cloned it: `antigen use oh-my-zsh` and the git/pip/docker/
# command-not-found bundles silently loaded nothing. Antigen's clone has
# oh-my-zsh.sh, which creates the dir itself. Remove the empty shell left by
# old runs so antigen clones it on the next zsh start.
ANTIGEN_OMZ="${HOME}/.antigen/bundles/robbyrussell/oh-my-zsh"
if [ -d "$ANTIGEN_OMZ" ] && [ ! -f "$ANTIGEN_OMZ/oh-my-zsh.sh" ]; then
    echo "Removing incomplete antigen oh-my-zsh bundle so antigen re-clones it..."
    rm -rf "$ANTIGEN_OMZ"
    # Drop antigen's compiled cache too (what `antigen reset` does), or it keeps
    # replaying the stale bundle list instead of noticing the missing clone.
    rm -f "${HOME}/.antigen/init.zsh" "${HOME}/.antigen/.resources"
fi

# conda-zsh-completion plugin
CONDA_PLUGIN_DIR="${HOME}/.oh-my-zsh/custom/plugins/conda-zsh-completion"
if [ ! -d "$CONDA_PLUGIN_DIR" ]; then
    echo "Installing conda-zsh-completion..."
    git clone https://github.com/esc/conda-zsh-completion "$CONDA_PLUGIN_DIR"
else
    echo "Already installed: conda-zsh-completion"
fi
