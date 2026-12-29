#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Launch in a clean Emacs with the local LispM UI checkout and this edition.
# EMACS and LISPM_UI let a caller select other compatible installations.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
ui=${LISPM_UI:-"$HOME/Agents/lispm-ui"}
if [ -z "${EMACS:-}" ]; then
    if [ -x /Applications/Emacs.app/Contents/MacOS/Emacs ]; then
        EMACS=/Applications/Emacs.app/Contents/MacOS/Emacs
    else
        EMACS=emacs
    fi
fi
if [ ! -r "$ui/lispm-ui.el" ] && [ ! -r "$ui/lispm-ui.elc" ]; then
    printf 'Set LISPM_UI to a LispM UI checkout. Tried %s\n' "$ui" >&2
    printf 'Tested LispM UI commit %s (see README.md)\n' "$(cat "$here/lispm-ui.rev")" >&2
    exit 1
fi
exec "$EMACS" -Q --no-splash \
    -L "$ui" -L "$here" -l lispm-tractatus \
    --eval '(when (display-graphic-p)
               (tool-bar-mode -1)
               (set-background-color "#f6f4ed")
               (set-fringe-mode 0)
               (add-hook (quote window-setup-hook) (lambda () (message nil)))
               (scroll-bar-mode -1)
               (set-frame-parameter nil (quote title) "Tractatus")
               (set-frame-size nil (min 1230 (floor (* 0.86 (display-pixel-width))))
                                   (min 820 (floor (* 0.82 (display-pixel-height)))) t))' \
    -f lispm-tractatus "$@"
