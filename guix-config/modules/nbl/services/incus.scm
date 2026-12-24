(define-module (nbl services incus)
  #:use-module (gnu services)
  #:use-module (gnu services shepherd)
  #:use-module (gnu services sysctl)
  #:use-module (gnu system accounts)
  #:use-module (gnu system shadow)
  #:use-module (guix records)
  #:use-module (guix gexp)
  #:use-module (gnu packages admin)
  #:use-module (gnu packages cdrom)
  #:use-module (gnu packages disk)
  #:use-module ((gnu packages pciutils) #:select (hwdata))
  #:use-module (gnu packages virtualization)
  #:use-module (nbl packages dnsmasq)
  #:use-module (nbl packages incus)
  #:use-module (nbl packages qemu)
  #:export (incus-service-type incus-configuration))

(define-record-type* <incus-configuration>
  incus-configuration make-incus-configuration
  incus-configuration?
  ;; Guix's own incus and qemu don't work here; see (nbl packages incus)
  ;; and (nbl packages qemu).  Another incus also needs share/incus-agent, as
  ;; in incus-7, or VMs silently get no agent and `incus exec' fails in them.
  (incus incus-configuration-incus
         (default incus-7))
  ;; Runs VMs, and its share/qemu has the UEFI firmware they boot.
  (qemu incus-configuration-qemu
        (default qemu-11))
  ;; Members of this group get full control of incusd through its socket.  So
  ;; it must not be "incus", the group that QEMU and dnsmasq run in.
  (group incus-configuration-group
         (default "incus-admin"))
  (extra-args incus-configuration-extra-args
              (default '())))

(define (incus-shepherd-service config)
  (let ((incus (incus-configuration-incus config))
        (qemu (incus-configuration-qemu config))
        (group (incus-configuration-group config))
        (extra-args (incus-configuration-extra-args config)))
    (list
     ;; AppArmor doesn't confine instances here.  Guix doesn't mount
     ;; securityfs, so incusd turns AppArmor off (`incus warning list' says
     ;; so); mounting it isn't enough, as Incus's profiles know nothing of
     ;; /gnu/store.  Containers still run as unprivileged UIDs and QEMU as
     ;; the user incus, but don't run untrusted code in a container with
     ;; security.privileged=true.
     ;;
     ;; There is no LXCFS, so /proc/meminfo, /proc/cpuinfo, /proc/uptime and
     ;; so on show containers the host's values.  Limits still apply; programs
     ;; just can't see them there.  Before adding it, note that LXC 6.0.1 runs
     ;; mount hooks, which LXCFS needs, with the container's environment and
     ;; while the host's files are still visible.  So an OCI image could run
     ;; its own code there, by setting LD_PRELOAD.
     (shepherd-service
      (provision '(incusd))
      (requirement '(user-processes networking))
      (start #~(make-forkexec-constructor
                (list #$(file-append incus "/bin/incusd")
                      "--group" #$group
                      #$@extra-args)
                ;; The incus package's wrapper covers its storage tools.
                ;; For finding QEMU, dnsmasq (managed bridges), sgdisk
                ;; (growing VM disks), swtpm (virtual TPMs), genisoimage
                ;; (cloud-init ISO drives), tar and the compressors
                ;; (unpacking images), skopeo (OCI images, from the system
                ;; profile) and kernel modules.  dnsmasq is our variant:
                ;; incusd parses its version, and Guix's says "UNKNOWN".
                #:environment-variables
                (list (string-append "PATH="
                                     #$qemu "/bin:"
                                     #$dnsmasq/version "/sbin:"
                                     #$gptfdisk "/bin:"
                                     #$swtpm "/bin:"
                                     #$cdrkit-libre "/bin:"
                                     "/run/current-system/profile/bin:"
                                     "/run/current-system/profile/sbin")
                      ;; As upstream packages it: VMs mount this directory
                      ;; and copy their agent from it on every boot.  With
                      ;; the agent on PATH instead, incusd copies it into a
                      ;; VM only when its mtime or size changed, and every
                      ;; store file has the same mtime, so a VM could keep
                      ;; an old agent after an upgrade.
                      (string-append "INCUS_AGENT_PATH="
                                     #$incus "/share/incus-agent")
                      ;; incusd looks for EDK2 firmware under the names
                      ;; QEMU ships it with.  Its vars file has no Secure
                      ;; Boot keys enrolled, so security.secureboot=true
                      ;; VMs boot, but without Secure Boot enforced.
                      ;; Guix's QEMU has no bios.bin, so security.csm=true
                      ;; (legacy BIOS) VMs can't start.
                      (string-append "INCUS_EDK2_PATH=" #$qemu "/share/qemu")
                      ;; Device names for `incus info --resources'.
                      (string-append "PCIDB_PATH="
                                     #$hwdata "/share/hwdata/pci.ids")
                      (string-append "INCUS_USBIDS_PATH="
                                     #$hwdata "/share/hwdata/usb.ids")
                      (string-append "LINUX_MODULE_DIRECTORY="
                                     "/run/booted-system/kernel/lib/modules"))
                ;; As upstream's unit; containers inherit it.
                #:resource-limits '((nofile 1048576 1048576))
                #:log-file "/var/log/incusd.log"))
      ;; As upstream splits it between two units: when the host shuts
      ;; down, SIGPWR, which shuts every instance down cleanly before
      ;; incusd exits (they start again with it); any other stop,
      ;; including `herd restart incusd' after a reconfigure and restarts
      ;; of services it requires, SIGTERM, which stops only the daemon and
      ;; leaves instances running.  Either way incusd first waits for
      ;; running operations, for up to core.shutdown_timeout (5 minutes).
      ;; Only incusd's own PID gets the signal: the tools it runs for those
      ;; operations, such as unsquashfs and rsync, are in its process group.
      ;;
      ;; If incusd isn't running when the host shuts down, nothing stops
      ;; the instances cleanly.  So before `herd stop incusd', run `incus
      ;; stop --all' unless incusd will be started again.
      ;;
      ;; ARGS: `herd stop incusd ARG' passes ARG on; without it that would
      ;; fail, and Shepherd would take incusd for stopped.
      (stop #~(lambda (process . args)
                (terminate-process (process-id process)
                                   (if (eq? (service-status root-service)
                                            'stopping)
                                       SIGPWR
                                       SIGTERM)
                                   #:grace-period 600)
                #f))
      ;; Restart incusd if it crashes.  This also restarts it after `incus
      ;; admin shutdown'; to stop all instances, use `incus stop --all'.
      (respawn? #t)))))

(define (incus-accounts config)
  (list (user-group
         (name (incus-configuration-group config))
         (system? #t))
        ;; incusd runs QEMU and dnsmasq as this user and group if they
        ;; exist, and otherwise as nobody, which other daemons use too.
        (user-group
         (name "incus")
         (system? #t))
        (user-account
         (name "incus")
         (group "incus")
         (system? #t)
         (comment "Incus's QEMU and dnsmasq user")
         (home-directory "/var/empty")
         (shell (file-append shadow "/sbin/nologin")))))

;; The host IDs that containers' users map to.  Guix gives root 65536, which
;; is one container's worth, so security.idmap.isolated=true, where each
;; container gets its own 65536, had none left.  This is enough for about 150
;; of them.  To change it, first delete root's line from /etc/subuid, where
;; Guix keeps existing entries.  (Not so in /etc/subgid: Guix's guix-daemon
;; service empties it on every activation, by opening it with "w+".  So other
;; users' ranges need a fixed start, or they move when this one changes.)
(define (incus-subids config)
  (let ((ranges (list (subid-range
                       (name "root")
                       (start 1000000)
                       (count 10000000)))))
    (subids-extension
     (subuids ranges)
     (subgids ranges))))

;; From upstream's "Server settings" page: containers share these limits,
;; and systemd in each one uses several inotify instances and some keys.
(define (incus-sysctls config)
  '(("fs.inotify.max_user_instances" . "1048576")
    ("fs.inotify.max_user_watches" . "1048576")
    ("kernel.keys.maxbytes" . "2000000")
    ("kernel.keys.maxkeys" . "2000")
    ("vm.max_map_count" . "262144")))

(define incus-service-type
  (service-type
   (name 'incus)
   (extensions
    (list (service-extension shepherd-root-service-type
                             incus-shepherd-service)
          (service-extension account-service-type
                             incus-accounts)
          (service-extension subids-service-type
                             incus-subids)
          (service-extension sysctl-service-type
                             incus-sysctls)))
   (default-value (incus-configuration))
   (description "Run the Incus daemon, for containers and VMs.")))
