## Requirements

```shell
brew install stow antidote zoxide fzf fd eza bat glow ripgrep neovim tree-sitter-cli node@24 imagemagick-full
# install formatters
nvim +'MasonInstall stylua shfmt prettierd taplo'
# let zsh read configs in .config
echo 'export ZDOTDIR="${ZDOTDIR:-$HOME/.config/zsh}"' >> ~/.zshenv
```

Apps: [Ghostty](https://ghostty.org), [Hammerspoon 2](https://www.hammerspoon.org/2/), [Surge](https://nssurge.com), [Alfred](https://www.alfredapp.com), [Tampermonkey](https://www.tampermonkey.net)

## Usage

```shell
cd dotfiles
stow -t "$HOME/.config" .
# unstow
stow -D -t "$HOME/.config" .
```

## About

This repository contains my personal configuration files for daily-driving on macOS.

It's not recommended to directly copy my configs, unless you know what they mean.

Check out my [blog](https://proxies.foo/).

<table>
  <tbody>
    <tr>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/98780506-d8bb-4d90-8a71-5bc252bffd95"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/9742f047-6045-4277-8837-e4d17c1186c4"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/be24130f-f18f-4321-b1a8-3e80d996c97a"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/5bc6fb57-d6a3-4680-bf68-073f9ee79093"
        />
      </td>
    </tr>
    <tr>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/02271457-d1f6-48a2-812e-dbc8b85d3e7f"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/24415f90-6902-45ef-9f47-d9f3ffc3040f"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/b7846f20-db4e-4540-8f8c-495154789d4a"
        />
      </td>
      <td>
        <img
          alt="image"
          src="https://github.com/user-attachments/assets/07d0b837-f7ce-4f82-bc84-02bfeeec7b5f"
        />
      </td>
    </tr>
  </tbody>
</table>
