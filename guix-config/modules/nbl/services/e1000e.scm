;; Turn off K1 on the onboard Intel NIC (I219-LM, 8086:550c, e1000e
;; driver) of the pc, a ThinkCentre M70s Gen 6.
;;
;; Every few days, always at night (00:19 to 04:26), the kernel logs
;; "NIC Link is Down" and the link never comes back on its own.  The
;; driver is wedged by then: unloading it logs "Hardware Error", which
;; e1000e_reset prints when init_hw fails.
;;
;; K1 is a power-saving state of the link between the chipset's MAC and
;; the I219 PHY.  Upstream disables it by default on a few Meteor Lake
;; and newer machines where it causes trouble (`disable_k1_list' in
;; drivers/net/ethernet/intel/e1000e/netdev.c); this machine isn't on
;; that list, and the driver treats its 550c as an Alder Lake part, so
;; it gets neither that nor the Meteor Lake K1 tweaks.  The driver's
;; `disable-k1' private flag turns K1 off; it resets with every driver
;; load, hence the udev rule.
;;
;; Commands:
;;
;; - After a reconfigure, the rule applies from the next driver load:
;;   reboot, or
;;     sudo modprobe -r e1000e && sudo modprobe e1000e
;;
;; - Check that K1 is off ("disable-k1  : on"):
;;     guix shell ethtool -- ethtool --show-priv-flags enp128s31f6
;;
;; - If the link dies anyway, the same reload brings it back (and the
;;   rule turns K1 off again):
;;     sudo modprobe -r e1000e && sudo modprobe e1000e
;;
;; - See whether it still happens: each drop is a "NIC Link is Down"
;;   with no "Link is Up" after it until a reload, which logs "Hardware
;;   Error".  If those continue, K1 wasn't the cause:
;;     sudo grep -E 'enp128s31f6: (NIC Link|Hardware Error)' /var/log/messages

(define-module (nbl services e1000e)
  #:use-module (gnu services)
  #:use-module ((gnu services base) #:select (udev-service-type
                                              file->udev-rule))
  #:use-module ((gnu packages networking) #:select (ethtool))
  #:use-module (guix gexp)
  #:export (e1000e-disable-k1-service-type))

(define e1000e-disable-k1-rule
  ;; $name is the interface's name after udev renamed it (enp128s31f6).
  (file->udev-rule
   "90-e1000e-disable-k1.rules"
   (mixed-text-file
    "90-e1000e-disable-k1.rules"
    "ACTION==\"add\", SUBSYSTEM==\"net\", DRIVERS==\"e1000e\", "
    "RUN+=\"" ethtool "/sbin/ethtool --set-priv-flags $name disable-k1 on\"\n")))

(define e1000e-disable-k1-service-type
  (service-type
   (name 'e1000e-disable-k1)
   (extensions
    (list (service-extension udev-service-type
                             (const (list e1000e-disable-k1-rule)))))
   (default-value #f)
   (description
    "Turn off the K1 power-saving state of e1000e network devices.")))
