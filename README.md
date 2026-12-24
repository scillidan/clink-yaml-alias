# clink-yaml-alias

Loads flat YAML `key: value` files into [doskey](https://chrisant996.github.io/clink) aliases for [Clink](https://chrisant996.github.io/clink). It also expands doskey aliases before Lua `onfilterinput` handlers, so aliases can invoke Lua-only commands (such as [clink-wd](https://github.com/scillidan/clink-wd)'s `wd`).

Authors: Kimi-K3.2-Flash🧙, DeepSeek-V4.1-Flash🧙, scillidan🤡

## Install

```cmd
scoop bucket add scripts https://github.com/scillidan/scoop-scripts
scoop install scripts/clink-yaml-alias
```

## Configuration

Each variable takes a `;`-separated list and expands `%VAR%` environment variables:

```cmd
REM directories, recursively scanned for *.yaml
set "CLINK_YAML_ALIAS_DIR=%USERPROFILE%\aliases;D:\aliases"
REM files, loaded after the directories; later files override earlier ones
set "CLINK_YAML_ALIAS_FILE=%USERPROFILE%\aliases.yaml;%USERPROFILE%\aliases-fzf.yaml"
```

## YAML format notes

- Single/double quotes and `#` comments are handled
- Block scalars (`|`/`>`) are ignored
- `$*` is appended unless the value already contains `$*` or `$1`–`$9`