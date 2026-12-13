# Strata for VS Code

Syntax highlighting for Strata modules (`.strata` files, SPEC.md sections 1 and 2), using a TextMate grammar. VS Code doesn't read tree-sitter grammars; `../tree-sitter-strata` is the grammar for Helix, Neovim and Zed.

To install, link this folder into VS Code's extensions folder, then reload:

```sh
ln -s "$PWD" ~/.vscode/extensions/strata-lang.strata-0.7.1
```

For Cursor, use `~/.cursor/extensions`.
