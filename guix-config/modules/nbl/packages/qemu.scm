(define-module (nbl packages qemu)
  #:use-module (guix packages)
  #:use-module (guix gexp)
  #:use-module (guix utils)
  #:use-module (gnu packages python-build)
  #:use-module (gnu packages virtualization))

;; Guix's QEMU is 10.2.1.  Upstream stopped the 10.2 branch at 10.2.4, and
;; about 55 later CVE fixes went only into 11.x.  This keeps Guix's recipe,
;; patches and snippet, with a newer tarball.  Drop it once Guix has 11.1.4
;; or later.
;;
;; To update: check the tarball's signature (QEMU signs with key
;; CEACC9E15534EBABB82D3FA03353C9CEF108B584), then put the hash that
;; `guix download https://download.qemu.org/qemu-VERSION.tar.xz' prints here.
(define-public qemu-11
  (package
    (inherit qemu)
    (version "11.1.4")
    (source
     (origin
       (inherit (package-source qemu))
       (uri (string-append "https://download.qemu.org/qemu-"
                           version ".tar.xz"))
       (sha256
        (base32 "0n3ln34jsvxhrg7mn3c1h2jjpprrfmgy0dv8j2bmfhkixgv97irf"))))
    (arguments
     (substitute-keyword-arguments (package-arguments qemu)
       ((#:phases phases #~%standard-phases)
        #~(modify-phases #$phases
            ;; New in 11.x: the functional tests' set_machine() starts a
            ;; QEMUMachine without a base_temp_dir, so it makes its temp
            ;; dir in the default, /var/tmp, which the build container
            ;; doesn't have.
            (add-after 'unpack 'use-tmp-for-test-machines
              (lambda _
                (substitute* '("python/qemu/machine/machine.py"
                               "python/qemu/machine/qtest.py")
                  (("base_temp_dir: str = \"/var/tmp\"")
                   "base_temp_dir: str = \"/tmp\""))))
            ;; New in 11.x: an exec: migration URI becomes `/bin/sh -c'
            ;; in this file, which Guix's patch-embedded-shebangs doesn't
            ;; cover.  Without this, `migrate exec:...' fails in the build
            ;; container, and in any environment without /bin/sh.
            (add-after 'patch-embedded-shebangs 'patch-migration-shell
              (lambda* (#:key inputs #:allow-other-keys)
                (substitute* "migration/channel.c"
                  (("\"/bin/sh\"")
                   (string-append "\"" (search-input-file inputs "/bin/sh")
                                  "\"")))))))))
    ;; New in 11.x: configure pip-installs the bundled qemu.qmp wheel and
    ;; QEMU's own python/ package (the "tooling" group in pythondeps.toml),
    ;; which needs these.  Without them pip tries PyPI, and the build has
    ;; no network.
    (native-inputs
     (modify-inputs (package-native-inputs qemu)
       (append python-setuptools python-wheel)))))
