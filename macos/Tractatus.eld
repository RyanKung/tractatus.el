;; LispM UI manifest. Only the app's entry point adjusts frame defaults.
(:name "Tractatus"
 :bundle-id "com.github.ryankung.tractatus"
 :version "0.1.1"
 :entry lispm-tractatus-standalone
 :entry-file "lispm-tractatus-standalone.el"
 :files ("../lispm-tractatus.el" "../lispm-tractatus-book.el"
         "../lispm-tractatus-drawing.el" "../lispm-tractatus-facts.el"
         "../lispm-tractatus-graph.el" "../lispm-tractatus-matrix.el"
         "../lispm-tractatus-reading.el" "../lispm-tractatus-terminal.el"
         "../lispm-tractatus-type.el" "../graph.json")
 :resources ("../COPYING" "../README.md" "../lispm-ui.rev" "NOTICES.md"
             ("../src/chinese.json" . "src/chinese.json")
             ("../src/ja.json" . "src/ja.json")
             ("../src/en.json" . "src/en.json")
             ("../src/german.json" . "src/german.json")
             ("../src/es.json" . "src/es.json")
             ("../src/messages.tsv" . "src/messages.tsv")
             ("../src/subjects.tsv" . "src/subjects.tsv")
             ("../src/score-123.tsv" . "src/score-123.tsv")
             ("../src/score-45.tsv" . "src/score-45.tsv")
             ("../src/score-67.tsv" . "src/score-67.tsv")))
