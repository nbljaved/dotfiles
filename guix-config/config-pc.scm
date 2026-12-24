;; This is an operating system configuration generated
;; by the graphical installer.
;;
;; Once installation is complete, you can learn and modify
;; this file to tweak the system configuration, and pass it
;; to the 'guix system reconfigure' command to effect your
;; changes.


;; Indicate which modules to import to access the variables
;; used in this configuration.
(use-modules
 (gnu)
 (gnu packages package-management)
 (gnu packages bash)
 (gnu packages admin)
 (gnu packages lisp-xyz)
 (gnu packages rust-apps)
 (gnu packages window-management)
 (gnu packages virtualization)
 (gnu packages rsync)
 ;; Only this: the kernel below is nonguix's `linux', not linux-libre.
 ((gnu packages linux) #:select (v4l2loopback-linux-module))
 (gnu services shepherd)
 ;; https://lists.nongnu.org/archive/html/guix-patches/2022-02/msg00365.html
 (gnu system file-systems)
 (gnu system accounts)                  ; for 'subuid-range'
 (nongnu packages linux)
 (nongnu packages firmware)
 (nongnu system linux-initrd)
 (srfi srfi-1)
 (guix inferior)
 (guix channels)
 (nbl packages incus)
 (nbl packages tailscale)
 (nbl services e1000e)
 (nbl services incus)
 (nbl services tailscale))

(use-package-modules
 android                                ; android-udev-rules
 curl
 docker
 containers
 emacs
 fonts
 lisp
 version-control)

(use-service-modules
 cups
 databases
 desktop
 docker
 dbus
 containers
 linux                                  ; kernel-module-loader-service-type
 networking
 nix
 ssh
 xorg)

(operating-system
 (kernel
  ;; https://github.com/nonguix/nonguix#pinning-package-versions
  ;;
  ;; When using substitutes is not an option, you may find that guix
  ;; system reconfigure recompiles the kernel frequently due to
  ;; version bumps in the kernel package. An inferior can be used to
  ;; pin the kernel version and avoid lengthy rebuilds.
  ;; (let*
  ;;     ((channels
  ;;       (list (channel
  ;;              (name 'nonguix)
  ;;              (url "https://gitlab.com/nonguix/nonguix")
  ;;              (commit "57c186c44fdec1461af63286cb9442424ca8a0b2")
  ;;              (introduction
  ;;               (make-channel-introduction
  ;;                "897c1a470da759236cc11798f4e0a5f7d4d59fbc"
  ;;                (openpgp-fingerprint
  ;;                 "2A39 3FFF 68F4 EF7A 3D29  12AF 6F51 20A0 22FB B2D5"))))
  ;;             (channel
  ;;              (name 'guix)
  ;;              (url "https://git.guix.gnu.org/guix.git")
  ;;              (commit "a88d6a45e422cede96d57d7a953439dc27c6a50c")
  ;;              (introduction
  ;;               (make-channel-introduction
  ;;                "9edb3f66fd807b096b48283debdcddccfea34bad"
  ;;                (openpgp-fingerprint
  ;;                 "BBB0 2DDF 2CEA F6A8 0D1D  E643 A2A0 6DF2 A33A 54FA"))))))
  ;;      (inferior
  ;;       (inferior-for-channels channels)))
  ;;   (first (lookup-inferior-packages inferior "linux" "6.14.11")))
  linux
  )
 (initrd microcode-initrd)
 (firmware (list linux-firmware))
 ;; Virtual webcams (/dev/video10 and 11), configured in kernel-arguments
 ;; and loaded by kernel-module-loader-service-type.  Guix builds it for
 ;; `kernel' above.
 (kernel-loadable-modules (list v4l2loopback-linux-module))
 (locale "en_IN.utf8")
 (timezone "Asia/Kolkata")
 (keyboard-layout (keyboard-layout "us" "altgr-intl"))
 (host-name "pc")

 ;; The list of user accounts ('root' is implicit).
 (users (cons* (user-account
                (name "nabeel")
                (comment "Nabeel Javed")
                (group "users")
                (home-directory "/home/nabeel")
                (shell (file-append bash "/bin/bash"))
                (supplementary-groups '("wheel" ;allow use of sudo, etc.
                                        "tty"
                                        "netdev"
                                        "lp" ;Users need to be in the lp group to access the D-Bus service, like bluetooth.
                                        "audio" ;sound card
                                        "video" ;video devices such as webcams
                                        "adbusers" ;adb (scrcpy) to an Android phone over USB
                                        "input"
                                        "cgroup" ;Adding the account to the "cgroup" group makes it possible to run podman commands.
                                        "incus-admin" ;use incusd (made by incus-service-type) without sudo
                                        ;; "docker"
                                        )))
               %base-user-accounts))

 ;; Packages installed system-wide.  Users can also install packages
 ;; under their own account: use 'guix search KEYWORD' to search
 ;; for packages and 'guix install PACKAGE' to install a package.
 (packages (append (list curl
                         tailscale

                         ;; docker
                         ;; docker-cli
                         ;; docker-compose
                         ;;
                         ;; podman
                         podman
                         podman-compose
                         ;;
                         incus-7        ; same build as incusd below
                         skopeo         ; for incus and incusd: OCI images
                         rsync
                         ;;
                         emacs
                         font-dejavu
                         font-fira-code
                         git
                         ;; nix (for devenv.sh and uv, etc.)
                         nix
                         ;;
                         ;; sway
                         ;; swaylock-effects
                         ;; swaybg
                         ;; swayidle
                         ;; waybar
                         ;; stumpwm
                         sbcl
                         (specification->package "stumpwm-with-slynk")
                         i3lock
                         ;; sbcl-slynk
                         ;; `(,stumpwm "lib")
                         ;; sbcl-stumpwm-ttf-fonts
                         xremap-x11)
                   %base-packages))

 ;; Below is the list of system services.  To search for available
 ;; services, run 'guix system search KEYWORD' in a terminal.
 (services
  (append (list (service tailscaled-service-type)
                (service xfce-desktop-service-type)

                ;; To configure OpenSSH, pass an 'openssh-configuration'
                ;; record as a second argument to 'service' below.
                (service openssh-service-type
                         (openssh-configuration
                          ;; Currently the default is #t but it's considered
                          ;; unsafe.  Explicitly pass #f.
                          (password-authentication? #f)))
                (service bluetooth-service-type
                         (bluetooth-configuration
                          (auto-enable? #t)))
                (service cups-service-type)
                ;; The iptables-service-type is required for Podman to be able
                ;; to setup its own networks.
                ;; (service dbus-root-service-type) ; part of %desktop-services
                ;; (service dhcpcd-service-type)
                (service iptables-service-type)
                (service rootless-podman-service-type
                         ;; With a fixed start, because files in Podman's
                         ;; storage have these IDs.  Guix empties /etc/subgid
                         ;; on every reconfigure and boot, and then picks a
                         ;; range without a start anew, after root's.
                         (rootless-podman-configuration
                          (subgids
                           (list (subid-range (name "nabeel")
                                              (start 165536)
                                              (count 65536))))
                          (subuids
                           (list (subid-range (name "nabeel")
                                              (start 165536)
                                              (count 65536))))))
                ;; Guix has no Incus service, so this one (from
                ;; modules/nbl/services) runs incusd, with incus-7 and
                ;; qemu-11: Guix's Incus (6.15) can't start containers
                ;; or exec into VMs here, and VMs run images from the
                ;; internet, so they get QEMU 11.x's CVE fixes.  After a
                ;; reconfigure, `sudo herd restart incusd' switches to a
                ;; new incusd without stopping instances.  A running VM
                ;; keeps its old QEMU until `incus restart NAME'; a reboot
                ;; from inside it may not be enough.
                (service incus-service-type)
                ;; (service docker-service-type)
                ;; Have to manually add containerd service to use in docker.
                ;; https://lists.nongnu.org/archive/html/guix-patches/2024-06/msg00177.html
                ;; (service containerd-service-type)
                (set-xorg-configuration
                 (xorg-configuration (keyboard-layout keyboard-layout)))
                (service screen-locker-service-type
                         (screen-locker-configuration
                          (name "i3lock")
                          (program (file-append i3lock "/bin/i3lock"))
                          (using-pam? #t)
                          (using-setuid? #f)))
                (service nix-service-type)
                ;; Realtime audio (Ardour, SuperCollider via pw-jack) for
                ;; the "audio" group, which nabeel is in.  rtprio 95, as
                ;; PipeWire ships, leaves 96-99 for kernel threads.
                (service pam-limits-service-type
                         (list
                          (pam-limits-entry "@audio" 'both 'rtprio 95)
                          (pam-limits-entry "@audio" 'both 'memlock 'unlimited)))
                ;; Let the "input" group write /dev/uinput (root-only by
                ;; default) so xremap runs without sudo: it reads
                ;; /dev/input/event* (already root:input) and emits the
                ;; remapped keys through a virtual uinput keyboard.
                (udev-rules-service 'uinput
                                    (udev-rule
                                     "99-uinput.rules"
                                     "KERNEL==\"uinput\", GROUP=\"input\", MODE=\"0660\", OPTIONS+=\"static_node=uinput\"\n"))
                ;; Let the "adbusers" group open Android phones' USB
                ;; device, so adb (and scrcpy, which runs it) works
                ;; without root.
                (udev-rules-service 'android android-udev-rules
                                    #:groups '("adbusers"))
                ;; The onboard ethernet loses its link every few days, at
                ;; night, and only a driver reload brings it back: turn
                ;; off its K1 power saving.  See
                ;; modules/nbl/services/e1000e.scm, which also lists the
                ;; commands to check it and to recover.
                (service e1000e-disable-k1-service-type)
                ;; Load v4l2loopback at boot; its options are in
                ;; kernel-arguments.
                (service kernel-module-loader-service-type
                         '("v4l2loopback")))
          ;; This is the default list of services we
          ;; are appending to.
          (modify-services %desktop-services
                           ;; can wayland for gdm, gnome
                           (gdm-service-type config =>
                                             (gdm-configuration
                                              (inherit config)
                                              (wayland? #f)))
                           (elogind-service-type
                            config =>
                            (elogind-configuration
                             (inherit config)
                             (handle-power-key 'suspend)))
                           ;; See https://gitlab.com/nonguix/nonguix Substitutes for nonguix
                           ;; enable substitute for nonguix - should help with large package eg: linux, firefox
                           (guix-service-type config => (guix-configuration
                                                         (inherit config)
                                                         ;; run guix-daemon without root privileges
                                                         (privileged? #f)
                                                         (substitute-urls
                                                          (append
                                                           (list
                                                            "https://substitutes.nonguix.org")
                                                           %default-substitute-urls))
                                                         (authorized-keys
                                                          (append
                                                           (list
                                                            (local-file
                                                             "./signing-key.pub"))
                                                           %default-authorized-guix-keys)))))))
 (bootloader (bootloader-configuration
              (bootloader grub-efi-bootloader)
              (targets (list "/boot/efi"))
              (keyboard-layout keyboard-layout)))

 ;; Specify a mapped device for the encrypted root partition.
 ;; The UUID is that returned by 'cryptsetup luksUUID'
 (mapped-devices
  (list (mapped-device
         (source (uuid "3a148436-3828-49a4-a5d0-af62c3925a40"))
         (target "cryptroot")
         (type luks-device-mapping))))

 ;; The list of file systems that get "mounted".  The unique
 ;; file system identifiers there ("UUIDs") can be obtained
 ;; by running 'blkid' in a terminal.
 (file-systems (cons* (file-system
                       (mount-point "/boot/efi")
                       (device (uuid "F2C5-824E"
                                     'fat32))
                       (type "vfat"))
                      (file-system
                       (mount-point "/")
		       (device (file-system-label "guix-root"))
                       (type "ext4")
		       (dependencies mapped-devices))
		      %base-file-systems))

 ;; https://guix.gnu.org/manual/devel/en/html_node/Swap-Space.html
 (swap-devices (list (swap-space (target "/swapfile")
                                 (dependencies (filter (file-system-mount-point-predicate "/")
                                                       file-systems)))))

 ;; Enables the swap file /swapfile for hibernation by telling the kernel about
 ;; the partition containing it (resume argument) and its offset on that
 ;; partition (resume_offset argument)
 ;;
 ;; See https://guix.gnu.org/manual/devel/en/html_node/Swap-Space.html to
 ;; understand how to get these values
 ;;
 ;; The v4l2loopback.* arguments are options for that module (see
 ;; kernel-loadable-modules): Guix's modprobe reads them from
 ;; /proc/cmdline, but never reads /etc/modprobe.d.  Two devices:
 ;; /dev/video10 for OBS's Virtual Camera, which passes the webcam on to
 ;; Meet/Teams while OBS holds the real one, and /dev/video11 for the
 ;; phone camera (scrcpy writes to it, OBS reads it).  OBS can't be told
 ;; which device to use: it takes the lowest-numbered free one, so its
 ;; device must come first or it takes the phone's.  exclusive_caps=1
 ;; makes a device show up as a camera only while something writes to it,
 ;; which Chrome needs to list it at all.  Labels can't hold spaces here.
 (kernel-arguments
  (cons* "resume=/dev/mapper/cryptroot"        ;device that holds /swapfile
         "resume_offset=34816"      ;offset of /swapfile on device
         "v4l2loopback.devices=2"
         "v4l2loopback.video_nr=10,11"
         "v4l2loopback.card_label=OBS-Virtual-Camera,Phone-Camera"
         "v4l2loopback.exclusive_caps=1,1"
         %default-kernel-arguments)))
