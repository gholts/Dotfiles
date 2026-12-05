# Default Browser

Switch the macOS default browser from Alfred.

## Keyword

- `db` lists browsers on this Mac, current default first. Type to filter.
- `↩` sets the selected browser as the system default. macOS asks for confirmation.
- `⌘↩` removes a browser from the switcher.
- Choose **Hidden Browsers** at the end of the list, or type `db hidden`, to add removed browsers back.

The keyword is configurable in Workflow Configuration.

## Shortcuts

1. In Workflow Configuration, choose a browser app for Shortcut 1–4.
2. In the workflow editor, double-click the matching **Shortcut** hotkey trigger and set a key combination.

Shortcuts work for hidden browsers too.

## Detection

Browsers are apps registered for both HTTPS links and HTML files, as reported by Launch Services. Hidden browsers are stored by bundle identifier in the workflow data folder.
