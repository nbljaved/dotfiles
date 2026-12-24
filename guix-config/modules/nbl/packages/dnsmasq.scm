(define-module (nbl packages dnsmasq)
  #:use-module (guix packages)
  #:use-module (guix gexp)
  #:use-module (guix utils)
  #:use-module (gnu packages dns))

;; Guix builds dnsmasq from a git checkout, where the VERSION file is still
;; the `$Format:%d$' placeholder that only `git archive' fills in, so
;; bld/get-version gives "UNKNOWN" and `dnsmasq --version' says "Dnsmasq
;; version UNKNOWN".  incusd reads the version from that line and refuses
;; to create a managed bridge when it can't parse it.  Drop this once Guix's
;; dnsmasq prints a real version.
;;
;; package/inherit, so that a security fix Guix ships as a graft gets the
;; same change.
(define-public dnsmasq/version
  (package/inherit dnsmasq
    (arguments
     (substitute-keyword-arguments (package-arguments dnsmasq)
       ((#:phases phases #~%standard-phases)
        #~(modify-phases #$phases
            (add-after 'unpack 'set-version
              (lambda _
                (call-with-output-file "VERSION"
                  (lambda (port)
                    (display #$(package-version dnsmasq) port)))))))))
    ;; It has Guix's name and version, so specs would be ambiguous.
    (properties `((hidden? . #t)
                  ,@(package-properties dnsmasq)))))
