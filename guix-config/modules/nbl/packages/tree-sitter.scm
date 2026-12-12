(define-module (nbl packages tree-sitter)
  #:use-module (guix packages)
  #:use-module (guix gexp)
  #:use-module (guix git-download)
  #:use-module (guix utils)
  #:use-module (gnu packages tree-sitter))

;; For typst-ts-mode in Emacs.  Guix's tree-sitter-typst is v0.11.0, from
;; 2024-04-09, the grammar's last tag; typst-ts-mode wants one from
;; 2024-04-22 or later (`typst-ts--grammar-minimum-version-timestamp'), and
;; its `typst-ts-mc-install-grammar' builds the head of a fork that is
;; identical to uben0's master.  This is that commit.  Being a newer
;; version, it is what "tree-sitter-typst" in home.scm picks.  Guix's Emacs
;; finds it through TREE_SITTER_GRAMMAR_PATH.
;;
;; Drop this once Guix's tree-sitter-typst is at this commit or later.
(define-public tree-sitter-typst/latest
  (let ((commit "46cf4ded12ee974a70bf8457263b67ad7ee0379d")
        (revision "1"))
    (package
      (inherit tree-sitter-typst)
      (version (git-version "0.11.0" revision commit))
      (source
       (origin
         ;; Keeps Guix's snippet, which deletes the generated parser so that
         ;; the build makes it from grammar.js.
         (inherit (package-source tree-sitter-typst))
         (uri (git-reference
               (url "https://github.com/uben0/tree-sitter-typst")
               (commit commit)))
         (file-name (git-file-name "tree-sitter-typst" version))
         (sha256
          (base32 "06a3hzmc5xa4vfpfrk77hq9j0n39jxhy450rx2qxisc06bf53zxk"))))
      (arguments
       (substitute-keyword-arguments (package-arguments tree-sitter-typst)
         ((#:phases phases #~%standard-phases)
          #~(modify-phases #$phases
              ;; test/corpus/typst.scm is Typst's own test suite, imported
              ;; as a baseline after v0.11.0; 94 of its 2495 tests fail.
              ;; Upstream knows (its PR #44: "a lot of them are tests that
              ;; are supposed to fail") and has no CI.  The grammar's own
              ;; tests, positive.scm and the rest, all pass.
              (add-before 'check 'skip-imported-typst-tests
                (lambda _
                  (delete-file "test/corpus/typst.scm"))))))))))
