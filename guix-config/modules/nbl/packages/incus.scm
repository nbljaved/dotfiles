(define-module (nbl packages incus)
  #:use-module (guix packages)
  #:use-module (guix download)
  #:use-module (guix gexp)
  #:use-module (guix utils)
  #:use-module (guix build-system gnu)
  #:use-module ((gnu packages compression) #:select (lz4 squashfs-tools-ng))
  #:use-module (gnu packages golang)
  #:use-module ((gnu packages linux) #:select (xfsprogs))
  #:use-module (gnu packages pkg-config)
  #:use-module (gnu packages sqlite)
  #:use-module (gnu packages virtualization))

;; Without this, every container fails to start with "Failed to create
;; cgroup at_mnt 24()".  Guix's elogind mounts a cgroup v1 hierarchy
;; (name=elogind) inside the cgroup2 /sys/fs/cgroup, so LXC 6.0.1 takes the
;; host for a hybrid one and sets up the container's cgroups for that, not
;; for the pure cgroup2 layout Incus asks for.  This makes LXC skip v1
;; hierarchies when /sys/fs/cgroup itself is cgroup2, as Incus does.  Drop
;; it once Guix's LXC or elogind setup stops tripping over this.
;;
;; package/inherit, so that a security fix Guix ships as a graft gets the
;; same change.
(define-public lxc/elogind
  (package/inherit lxc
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
                    (error "cgfsng.c has changed; update this patch")))))))))
    ;; It has Guix's name and version, so specs would be ambiguous.
    (properties `((hidden? . #t)
                  ,@(package-properties lxc)))))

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
    (version "7.8")
    (source
     (origin
       (method url-fetch)
       (uri (string-append "https://linuxcontainers.org/downloads/incus/incus-"
                           version ".tar.xz"))
       (sha256
        (base32 "0z2jbjirfnrpnk5s1xb14rc4f9smmy0xnz6ca8f0lb9px3h24b2j"))))
    (build-system gnu-build-system)
    (arguments
     (list
      #:tests? #f                       ;as in Guix's incus
      #:phases
      #~(modify-phases %standard-phases
          (delete 'configure)
          ;; incusd embeds scripts that it gives to VMs, such as the one
          ;; that starts incus-agent.  These phases would point their
          ;; #!/bin/sh into /gnu/store, which VMs don't have.  The build
          ;; itself runs no scripts from the source.
          (delete 'patch-source-shebangs)
          (delete 'patch-generated-file-shebangs)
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
              ;; One agent for each system and x86 architecture that Incus
              ;; supports in VMs, for INCUS_AGENT_PATH, with the names
              ;; incusd looks for.
              (define (build-agent os arch file)
                (setenv "GOOS" os)
                (setenv "GOARCH" arch)
                (invoke "go" "build" "-v" "-tags" "agent,netgo"
                        "-ldflags" "-s -w"
                        "-o" (string-append #$output "/share/incus-agent/"
                                            file)
                        "./cmd/incus-agent"))
              (build-agent "linux" "amd64" "incus-agent.linux.x86_64")
              (build-agent "linux" "386" "incus-agent.linux.i686")
              (build-agent "windows" "amd64" "incus-agent.windows.x86_64")
              (build-agent "windows" "386" "incus-agent.windows.i686")
              (build-agent "darwin" "amd64" "incus-agent.macos.x86_64")
              (build-agent "freebsd" "amd64" "incus-agent.freebsd.x86_64")
              (build-agent "netbsd" "amd64" "incus-agent.netbsd.x86_64")))
          ;; The build already put everything in place.
          (delete 'install)
          (add-after 'build 'wrap-binaries
            ;; The same programs as Guix's incus puts on PATH, plus
            ;; xfsprogs, for storage volumes with block.filesystem=xfs, and
            ;; lz4 and squashfs-tools-ng, for images and backups compressed
            ;; with lz4 or squashfs.
            ;;
            ;; To use LVM storage pools, also install
            ;; thin-provisioning-tools and point lvm at it in
            ;; /etc/lvm/lvm.conf (thin_check_executable and so on).  lvm
            ;; looks in /usr/sbin, and without them it can't check or repair
            ;; a pool's metadata.
            (lambda* (#:key inputs #:allow-other-keys)
              (let ((path (map (lambda (program)
                                 (dirname (search-input-file inputs program)))
                               '("/bin/btrfs" "/bin/getfattr" "/bin/lz4"
                                 "/bin/rsync" "/bin/sqfs2tar"
                                 "/bin/unsquashfs" "/bin/xdelta3"
                                 "/sbin/apparmor_parser" "/sbin/criu"
                                 "/sbin/ip" "/sbin/lvm" "/sbin/mkfs.xfs"
                                 "/sbin/nft" "/sbin/zfs"))))
                (for-each
                 (lambda (file)
                   ;; A static binary, to copy to the machine being
                   ;; migrated, where a wrapper script couldn't run.
                   (unless (string=? (basename file) "incus-migrate")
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
       ;; For wrap-binaries.
       (append lz4 squashfs-tools-ng xfsprogs)
       ;; Without this, no container starts.
       (replace "lxc" lxc/elogind)))
    ;; Guix's lists programs that aren't built here.
    (description
     "Incus is a manager for system containers, application (OCI) containers
and virtual machines, with a REST API.  It runs full Linux systems from images
of many distributions, on one machine or on a cluster.

This package provides the following commands:
@itemize
@item incus - command line client
@item incusd - the daemon
@item incus-user - daemon that gives users access to their own project only
@item incus-benchmark - measure how fast a daemon creates and starts containers
@item incus-migrate - turn a physical or virtual machine into an instance
@item incus-simplestreams - manage the files of a static image server
@item lxc-to-incus - import LXC containers
@item fuidshift - shift the UIDs and GIDs of a file system tree
@end itemize

It also has the agents that incusd runs inside Linux, Windows, macOS, FreeBSD
and NetBSD virtual machines, in @file{share/incus-agent}.")))
