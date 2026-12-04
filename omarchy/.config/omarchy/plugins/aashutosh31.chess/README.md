# Chess Bot

A compact, playable 8×8 chessboard in the Omarchy bar. Play as White or Black
against a local bot, choose an approximate strength from 800 to 2000, and flip
the board. The displayed strength is a tuning scale, not a measured Elo rating.

## Requirements

- Omarchy 4.5+ with the shell plugin system.
- Node.js available as `node` on `PATH`; the bot is started locally once per
  move. No packages are downloaded at runtime.
- A Nerd Font is recommended for the chess-piece glyphs.

## Install

From the dotfiles repository root:

```sh
mkdir -p "$HOME/.config/omarchy/plugins"
cp -a omarchy/.config/omarchy/plugins/aashutosh31.chess \
  "$HOME/.config/omarchy/plugins/"
omarchy plugin validate "$HOME/.config/omarchy/plugins/aashutosh31.chess"
omarchy bar put aashutosh31.chess --section right
```

The tracked `shell.json` also enables it when the dotfiles configuration is
installed.

After the plugin has a dedicated public repository, install with:

```sh
omarchy plugin add <plugin-repository-url> --enable
```

## Privacy

The plugin makes no network requests, sends no telemetry, and stores no game
history. The current FEN position and selected strength are passed as arguments
to a local Node.js process running the bundled bot. The game remains in memory
in the shell while the panel is open.

Omarchy plugins run unsandboxed with your user permissions. Review the source
before enabling any plugin.

## Use

Add `aashutosh31.chess` to a bar section, then click its knight icon. Select
**White** or **Black** to start a new game as that side. Use the slider to set
the bot's approximate strength (800–2000). Click a piece and then a highlighted
legal destination. **New**, **Undo**, and **Flip** control the current game.

## Local validation

```sh
omarchy plugin validate .
qmllint -I "$OMARCHY_PATH/shell" ./*.qml
```

Remove it with:

```sh
omarchy plugin remove aashutosh31.chess
```

## License

The plugin code is MIT-licensed. The chess rules implementation is based on
`chess.js` 0.13.4 by Jeff Hlywa and is BSD-2-Clause licensed; its copyright
notice and disclaimer are retained in `chesslib.js` and in the bundled copy in
`bot.js`. See `LICENSE`.
