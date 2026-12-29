# Tractatus for LispM

Read all 526 propositions of Wittgenstein’s *Tractatus Logico-Philosophicus* alongside one editable diagram. Cut an arrow six levels down, turn the page, then switch to the matrix. The same arrow is still missing.

[Download for Apple Silicon](https://github.com/RyanKung/tractatus.el/releases/download/v0.1.1/Tractatus-0.1.1-macOS-arm64.zip) · [Install with LispM App Store](#lispm-app-store) · [Keyboard shortcuts](#keyboard-shortcuts)

![Proposition 4.001 in the Mac app, with the network on the left and English and German readings on the right](docs/screenshots/network.png)

## Install

### Standalone Mac app

On an **Apple Silicon Mac running macOS 15 or later**, [download the ZIP](https://github.com/RyanKung/tractatus.el/releases/download/v0.1.1/Tractatus-0.1.1-macOS-arm64.zip), unzip it and move `Tractatus.app` to Applications. The book, GNU Emacs and LispM UI are bundled. The app works offline.

This build has an ad hoc signature and has not been notarized by Apple. [Gatekeeper may block the first launch](https://support.apple.com/102445). The [release page](https://github.com/RyanKung/tractatus.el/releases/tag/v0.1.1) includes a SHA-256 checksum and a detached GPG signature for the checksum file.

### LispM App Store

Open **App Store** in LispM Desktop and press `g` to refresh the [catalog](https://github.com/LispMachineLab/lispm-store/blob/main/catalog.eld). Once the catalog includes **Tractatus**, search for it, choose **Get**, then open it from **Applications**. The Store installs the reader and LispM UI from pinned Git revisions into your Emacs environment.

## Compare two branches

Start with an unedited diagram. Press `i`, enter `4.001` and press Return. In this model, A depicts the whole network and B depicts A. Each picture contains another A and B.

1. Press `j` and enter `ABAAAA`. Each letter takes you one level deeper.
2. Use `e` to select `k → l`. Press `x` to cut that one arrow.
3. Press `c` to compare `ABAAAA` with `BBAAAA`. The dotted gap on the left faces a solid arrow on the right. The outermost A now has two mismatches and B has one.

![Paired branches at ABAAAA and BBAAAA, with the missing arrow highlighted on the left](docs/screenshots/pair.png)

Press `m` to see the same comparison in the matrix. Read from row `k` to column `l`. Each diagonal block keeps its place inside its parent.

![The same selection in the two enlarged matrix blocks, with both paths and the outer truth values visible](docs/screenshots/matrix.png)

Hover over an arrow or cell to see its endpoints and address. Click once to select it and again to edit it. Marked counterparts can be edited directly. Select a false judgment under **Outermost** to visit a mismatch. In a terminal, use Tab and Return to select a link, then `x` to edit it.

## Keyboard shortcuts

The header arrows turn pages in printed order. The chapter numbers jump to the start of each section. English opens by default with the German text alongside it.

| Key | Action |
| --- | --- |
| ← or `p`, → or `n` | Read the previous or next proposition |
| `i` or `/` | Enter a proposition number or search titles and text |
| `l` | Choose English, Chinese, Japanese, German, Spanish or the system language |
| `d` | Show or hide the parallel German text |
| `m` | Switch between network and matrix |
| `a` or `b` | Enter a branch, moving both sides together in paired mode |
| `j` | Enter an absolute path |
| Backspace or Esc | Go up one level |
| `0` | Return to the overview |
| `c` | Enter or leave paired mode |
| `e` / `x` | Select a link by its endpoints / cut or rejoin it |
| `s` | Open **Link matches** to edit a chain or every copy of a link |
| `v` then `a` or `b` | Withdraw or restore a local projection |
| `u` | Undo a move or edit while keeping the current view and language |
| Tab / Return | Move to a control / activate it |
| `g` / `q` | Redraw / leave the reader |

The reader saves your place, language, view, selection, branch path and edits in `lispm-tractatus.eld`. The Mac app keeps this file in `~/Library/Application Support/com.github.ryankung.tractatus/`. In Emacs it lives under `user-emacs-directory`. For a temporary session, set `lispm-tractatus-state-file` to `nil` before opening the reader. Undo history lasts for the life of the buffer.

## Run from source

Use GNU Emacs 30.1 or later with SVG support for the graphical view. The package runs independently of LispM Desktop. From the repository root, check out the [LispM UI 0.17.0](https://github.com/LispMachineLab/lispm-ui/releases/tag/v0.17.0) revision recorded in [lispm-ui.rev](lispm-ui.rev).

```sh
git clone https://github.com/LispMachineLab/lispm-ui.git ../lispm-ui
git -C ../lispm-ui checkout --detach "$(cat lispm-ui.rev)"
export LISPM_UI="$PWD/../lispm-ui"
./Tractatus.command
```

To use an existing Emacs session, add both checkout directories to `load-path`, evaluate `(require 'lispm-tractatus)` and run `M-x lispm-tractatus`.

The reader loads the five editions, interface translations, topic links and visual cues from [src/](src/). [graph.json](graph.json) defines the 60 vertices and 149 visible links in one frame. When a link also appears in a child frame, both views refer to the same fact. The reader compares the branches at every depth, including the levels too small to draw.

### Checks

Run `make check` from the repository root with `LISPM_UI` set as above. The checks compile a temporary copy with warnings treated as errors, run Checkdoc and execute the ERT suite. They use GNU `timeout`. If your system installs it as `gtimeout`, use `make check TIMEOUT=gtimeout`.

### Build the Mac app

On Apple Silicon, install the Xcode Command Line Tools and `rsvg-convert` from librsvg. Set `EMACS_APP` to a self-contained Emacs.app with SVG support. The release uses [Emacs+ 31.1 build 364 for arm64 and macOS 15](https://github.com/d12frosted/homebrew-emacs-plus/releases/download/cask-stable-364/emacs-plus-31.1-arm64-15.zip). The runtime archive’s SHA-256 is `76acc048cf3413ae15fc099ef7242143add7e6ab348bd84f7341b6419320a38a`.

```sh
EMACS_APP=/Applications/Emacs.app make release
```

The [build script](macos/build.sh) packages the files listed in the [manifest](macos/Tractatus.eld) with LispM UI, signs the app locally and verifies the signature. It writes the ZIP and its checksum to `dist/`.

## Text and license

The German text follows [The Ludwig Wittgenstein Project’s transcription of the 1922 edition](https://www.wittgensteinproject.org/w/index.php?title=Logisch-philosophische_Abhandlung&oldid=11292). The other four readings are abridged. The reader renders formulas in text and uses captions for inline illustrations. The diagrams and cross-references are editorial interpretations.

The original reader code is © 2026 Ryan Kung and licensed under [GPL-3.0-or-later](COPYING). This license covers only the reader code. See [edition credits, bundled components and source links](macos/NOTICES.md).
