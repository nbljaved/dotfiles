(define-module (nbl packages incus)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix gexp)
  #:use-module (guix utils)
  #:use-module (guix build-system gnu)
  #:use-module (gnu packages golang)
  #:use-module (gnu packages pkg-config)
  #:use-module (gnu packages sqlite)
  #:use-module (gnu packages virtualization))

;; Without this, every container fails to start with "Failed to create
;; cgroup at_mnt 24()".  Guix's elogind mounts a cgroup v1 hierarchy
;; (name=elogind) inside the cgroup2 /sys/fs/cgroup, so LXC 6.0.1 takes the
;; host for a hybrid one and sets up the container's cgroups for that, not
;; for the pure cgroup2 layout Incus asks for.  This makes LXC skip v1
;; hierarchies when /sys/fs/cgroup itself is cgroup2, as Incus does.  Drop
;; it once Guix's LXC or elogind setup stops tripping over this.  Hidden:
;; it has Guix's name and version, so specs would be ambiguous.
(define-public lxc/elogind
  (hidden-package
   (package
     (inherit lxc)
     (arguments
      (substitute-keyword-arguments (package-arguments lxc)
        ((#:phases phases #~%standard-phases)
         #~(modify-phases #$phases
             (add-after 'unpack 'ignore-v1-on-cgroup2-root
               (lambda _
                 (let ((patched? #f))
                   (substitute* "src/lxc/cgroups/cgfsng.c"
                     (("type = LEGACY_HIERARCHY;" all)
                      (set! patched? #t)
                      (string-append "if (unified_cgroup_fd(ops->dfd_mnt)) "
                                     "continue; " all)))
                   ;; substitute* silently skips a pattern that matches nothing.
                   (unless patched?
                     (error "cgfsng.c has changed; update this patch"))))))))))))

;; Guix's incus is 6.15.0, from August 2025.  This builds upstream's release
;; tarball, whose vendor/ has every Go dependency at the versions in go.sum;
;; Guix packages each one separately, and 7.x needs many newer ones.  It
;; links Guix's cowsql, so vendor/cowsql and vendor/raft go unused.
;;
;; Keep building in Go module mode, as upstream's Makefile does.  Guix's
;; go-build-system uses GOPATH mode, whose Go 1.20 GODEBUG defaults break
;; `incus exec' into VMs ("websocket: bad handshake").  Check a build with
;; `go version -m BINARY | grep DefaultGODEBUG'.
;;
;; To update: check the tarball's signature (Incus signs with key
;; 602F567663E593BCBD14F338C638974D64792D67), put the hash that `guix
;; download https://linuxcontainers.org/downloads/incus/incus-VERSION.tar.xz'
;; prints here, and check go.mod's `go' line: GOTOOLCHAIN=local refuses to
;; build unless go-1.NN below is at least that version, patch release
;; included.
(define-public incus-7
  (package
    (inherit incus)
    (version "7.7")
    (source
     (origin
       (method url-fetch)
       (uri (string-append "https://linuxcontainers.org/downloads/incus/incus-"
                           version ".tar.xz"))
       (sha256
        (base32 "0j3sbbmvjlxaclgcyf9bvxc0blw6vwg1by7xmgvp414pky4k0m71"))))
    (build-system gnu-build-system)
    (arguments
     (list
      #:tests? #f                       ;as in Guix's incus
      #:phases
      #~(modify-phases %standard-phases
          (delete 'configure)
          (replace 'build
            (lambda _
              (setenv "HOME" "/tmp")    ;for GOPATH and GOCACHE
              ;; Build with this Go and vendor/; fetch nothing.
              (setenv "GOTOOLCHAIN" "local")
              (setenv "GOPROXY" "off")
              (setenv "GOFLAGS" "-mod=vendor -trimpath")
              (setenv "GOBIN" (string-append #$output "/bin"))
              ;; As upstream's Makefile, target `build', but without the
              ;; test and developer tools its `./...' also installs.
              (setenv "CGO_LDFLAGS_ALLOW"
                      "(-Wl,-wrap,pthread_create)|(-Wl,-z,now)")
              (invoke "go" "install" "-v" "-tags" "libsqlite3"
                      "./cmd/fuidshift" "./cmd/incus" "./cmd/incus-benchmark"
                      "./cmd/incusd" "./cmd/incus-simplestreams"
                      "./cmd/incus-user" "./cmd/lxc-to-incus")
              (setenv "CGO_ENABLED" "0")
              (invoke "go" "install" "-v" "-tags" "netgo"
                      "./cmd/incus-migrate")
              (invoke "go" "install" "-v" "-tags" "agent,netgo"
                      "./cmd/incus-agent")))
          ;; `go install' already put everything in bin/.
          (delete 'install)
          (add-after 'build 'wrap-binaries
            ;; The same programs as Guix's incus puts on PATH.
            (lambda* (#:key inputs #:allow-other-keys)
              (let ((path (map (lambda (program)
                                 (dirname (search-input-file inputs program)))
                               '("/bin/btrfs" "/bin/getfattr" "/bin/rsync"
                                 "/bin/unsquashfs" "/bin/xdelta3"
                                 "/sbin/apparmor_parser" "/sbin/criu"
                                 "/sbin/ip" "/sbin/lvm" "/sbin/nft"
                                 "/sbin/zfs"))))
                (for-each
                 (lambda (file)
                   ;; Static binaries meant to run elsewhere, where a
                   ;; wrapper script couldn't: incusd copies incus-agent
                   ;; into each VM, and incus-migrate is copied to the
                   ;; machine being migrated.
                   (unless (member (basename file)
                                   '("incus-agent" "incus-migrate"))
                     (wrap-program file `("PATH" ":" prefix ,path))))
                 (find-files (string-append #$output "/bin")))))))))
    (native-inputs (list go-1.26 pkg-config))
    (inputs
     (modify-inputs (package-inputs incus)
       ;; Never used by the binaries, which find QEMU, dnsmasq and skopeo
       ;; (for OCI images) on PATH; 7.x has no libdqlite.
       (delete "dnsmasq" "libdqlite" "qemu" "skopeo")
       ;; For go-sqlite3 and go-cowsql; libdqlite used to bring it.
       (append sqlite)
       ;; Without this, no container starts.
       (replace "lxc" lxc/elogind)))))
