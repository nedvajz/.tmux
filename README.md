# Tmux Configuration

Personal tmux configuration files.

## Files

- `tmux.conf` - Main tmux configuration
- `tmux-help` - Quick reference for keybindings
- `tab-rows.conf`, `tab-rows.sh` - Window tabs over several status lines when they do not fit one

## Tests

```bash
make test
```

Runs against an isolated tmux server; the live one is never touched.

## Installation

```bash
make init
```

This symlinks `tmux.conf` to `~/.tmux.conf`.

## Help

Press `F1` within a tmux session to view keybinding reference.
