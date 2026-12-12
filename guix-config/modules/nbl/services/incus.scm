(define-module (nbl services incus)
  #:use-module (gnu services)
  #:use-module (gnu services shepherd)
  #:use-module (gnu system shadow)
  #:use-module (guix records)
  #:use-module (guix gexp)
  #:use-module (gnu packages cdrom)
  #:use-module (gnu packages disk)
  #:use-module (gnu packages virtualization)
  #:use-module (nbl packages dnsmasq)
  #:use-module (nbl packages incus)
  #:use-module (nbl packages qemu)
  #:export (incus-service-type incus-configuration))

(define-record-type* <incus-configuration>
  incus-configuration make-incus-configuration
  incus-configuration?
  ;; Guix's own incus and qemu don't work here; see (nbl packages incus)
  ;; and (nbl packages qemu).
  (incus incus-configuration-incus
         (default incus-7))
  ;; Runs VMs, and its share/qemu has the UEFI firmware they boot.
  (qemu incus-configuration-qemu
        (default qemu-11))
  ;; Members of this group get full control of incusd through its socket.
  (group incus-configuration-group
         (default "incus-admin"))
  (extra-args incus-configuration-extra-args
              (default '())))

;; For INCUS_AGENT_PATH, as upstream packages it: VMs mount this directory
;; and copy their agent from it on every boot.  With the agent on PATH
;; instead, incusd copies it into a VM only when its mtime or size changed,
;; and every store file has the same mtime, so a VM could keep an old agent
;; after an upgrade.  The agent is copied, not symlinked: the VM couldn't
;; follow a link into /gnu/store.  Guix's incus wraps it in a shell script
;; and keeps the binary as .incus-agent-real.
(define (incus-agent-directory incus)
  (computed-file "incus-agent"
                 #~(let ((wrapped (string-append #$incus
                                                 "/bin/.incus-agent-real")))
                     (mkdir #$output)
                     (copy-file (if (file-exists? wrapped)
                                    wrapped
                                    (string-append #$incus "/bin/incus-agent"))
                                (string-append #$output "/incus-agent.linux."
                                               (utsname:machine (uname)))))))

(define (incus-shepherd-service config)
  (let ((incus (incus-configuration-incus config))
        (qemu (incus-configuration-qemu config))
        (group (incus-configuration-group config))
        (extra-args (incus-configuration-extra-args config)))
    (list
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
                      (string-append "INCUS_AGENT_PATH="
                                     #$(incus-agent-directory incus))
                      ;; incusd looks for EDK2 firmware under the names
                      ;; QEMU ships it with.  Its vars file has no Secure
                      ;; Boot keys enrolled, so security.secureboot=true
                      ;; VMs boot, but without Secure Boot enforced.
                      ;; Guix's QEMU has no bios.bin, so security.csm=true
                      ;; (legacy BIOS) VMs can't start.
                      (string-append "INCUS_EDK2_PATH=" #$qemu "/share/qemu")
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
      (stop #~(lambda (process)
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
         (system? #t))))

(define incus-service-type
  (service-type
   (name 'incus)
   (extensions
    (list (service-extension shepherd-root-service-type
                             incus-shepherd-service)
          (service-extension account-service-type
                             incus-accounts)))
   (default-value (incus-configuration))
   (description "Run the Incus daemon, for containers and VMs.")))
