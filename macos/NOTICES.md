# Tractatus distribution notices

The original [Tractatus reader code](https://github.com/RyanKung/tractatus.el/tree/v0.1.2) is © 2026 Ryan Kung and licensed under [GPL-3.0-or-later](https://github.com/RyanKung/tractatus.el/blob/v0.1.2/COPYING). This license applies only to the reader code. The book, translations and bundled components retain their respective credits and terms.

## Text and diagrams

Ludwig Wittgenstein’s German text follows [The Ludwig Wittgenstein Project’s transcription of the 1922 edition](https://www.wittgensteinproject.org/w/index.php?title=Logisch-philosophische_Abhandlung&oldid=11292). The edition resets the formulas and draws on [Kevin C. Klement’s parallel edition](https://people.umass.edu/klement/tlp/tlp.pdf) for the illustrations. The reader displays the illustrations’ captions.

The first nine Chinese passages, from 1 through 2.01, use the translations supplied to the project. The remaining Chinese passages are abridgments. The English, Japanese and Spanish readings follow the Chinese text. The editable network, matrix, topic divisions and cross-references are interpretive additions.

## Components and sources

- [LispM UI 0.17.0](https://github.com/LispMachineLab/lispm-ui/tree/4fbdfbb0f339911fc635767a6dff5ca15dc7051f) provides the interface library, launcher and packager. Copyright Ryan.K and contributors, AGPL-3.0-or-later. The Mac app includes the Lisp sources under `Contents/Resources/app/lisp/` and the files `COPYING.LispM-UI` and `launcher.c` under `Contents/Resources/app/resources/`.
- The Unix packages and Windows ZIP include LispM UI sources and its license under `lispm-ui/`. The Linux and FreeBSD packages use the system's own GNU Emacs.
- The Windows ZIP includes the [GNU Emacs 30.2 Windows distribution](https://ftp.gnu.org/gnu/emacs/windows/emacs-30/), GPL-3.0-or-later, with its notices under `runtime/`. See [GNU Emacs 30.2 sources](https://ftp.gnu.org/gnu/emacs/emacs-30.2.tar.xz) and the [Windows dependency sources](https://ftp.gnu.org/gnu/emacs/windows/). Bundled libraries retain their own licenses.
- [GNU Emacs 31.1](https://github.com/emacs-mirror/emacs/tree/a360712c9d272d950d8d8255ef74570f7e90b7d9) is copyright Free Software Foundation, Inc. and contributors, GPL-3.0-or-later. See `Contents/Resources/etc/COPYING` and the notices shipped with Emacs.
- The embedded Mac runtime comes from [Emacs+ stable cask build 364](https://github.com/d12frosted/homebrew-emacs-plus/releases/tag/cask-stable-364). Its [build scripts, patches and dependency recipes](https://github.com/d12frosted/homebrew-emacs-plus/tree/bfeebbd66e4fe91f3402b235f79f7dde22d8adea) are available separately. Bundled libraries retain their own licenses.

The [build instructions](https://github.com/RyanKung/tractatus.el/blob/v0.1.2/README.md#build-the-mac-app) and [packaging script](https://github.com/RyanKung/tractatus.el/blob/v0.1.2/macos/build.sh) document the runtime, launcher, icons, signing and resource layout.
