;;; unmount-test.el --- ERT tests for unmount.el -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Blaine Mooers

;; Author: Blaine Mooers <blaine-mooers@ou.edu>

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; These tests never call the real diskutil.  Every shell call goes
;; through `unmount--call', which the tests replace with a fake that
;; returns canned property lists and records the commands it saw.
;; The tests therefore run on any operating system.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'unmount)

;;;; Fixtures

(defun unmount-test--plist (pairs)
  "Return an XML property list string for the dict PAIRS.
PAIRS is a list of (KEY . VALUE).  VALUE may be a string, an
integer, t, or the keyword :false."
  (concat
   "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
   "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" "
   "\"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
   "<plist version=\"1.0\">\n<dict>\n"
   (mapconcat
    (lambda (pair)
      (let ((value (cdr pair)))
        (concat "\t<key>" (car pair) "</key>\n\t"
                (cond ((eq value t) "<true/>")
                      ((eq value :false) "<false/>")
                      ((integerp value) (format "<integer>%d</integer>" value))
                      (t (format "<string>%s</string>" value)))
                "\n")))
    pairs "")
   "</dict>\n</plist>\n"))

(defconst unmount-test--usb
  (unmount-test--plist
   '(("BusProtocol" . "USB")
     ("DeviceIdentifier" . "disk4s2")
     ("Ejectable" . t)
     ("FilesystemName" . "exfat")
     ("FilesystemUserVisibleName" . "ExFAT")
     ("Internal" . :false)
     ("MountPoint" . "/Volumes/Backup")
     ("ParentWholeDisk" . "disk4")
     ("RemovableMedia" . :false)
     ("TotalSize" . 2000398934016)
     ("VolumeName" . "Backup")))
  "Diskutil output for a USB hard drive.")

(defconst unmount-test--usb-second-partition
  (unmount-test--plist
   '(("BusProtocol" . "USB")
     ("DeviceIdentifier" . "disk4s3")
     ("Ejectable" . t)
     ("FilesystemName" . "apfs")
     ("Internal" . :false)
     ("MountPoint" . "/Volumes/Archive")
     ("ParentWholeDisk" . "disk4")
     ("TotalSize" . 1000000000)
     ("VolumeName" . "Archive")))
  "Diskutil output for a second partition on the same USB drive.")

(defconst unmount-test--sd-card
  (unmount-test--plist
   '(("BusProtocol" . "Secure Digital")
     ("DeviceIdentifier" . "disk5s1")
     ("Ejectable" . t)
     ("FilesystemName" . "msdos")
     ("Internal" . t)
     ("MountPoint" . "/Volumes/CAMERA")
     ("ParentWholeDisk" . "disk5")
     ("RemovableMedia" . t)
     ("TotalSize" . 64000000000)
     ("VolumeName" . "CAMERA")))
  "Diskutil output for an SD card in a built in reader.")

(defconst unmount-test--internal
  (unmount-test--plist
   '(("BusProtocol" . "Apple Fabric")
     ("DeviceIdentifier" . "disk3s7")
     ("Ejectable" . :false)
     ("FilesystemName" . "apfs")
     ("Internal" . t)
     ("MountPoint" . "/Volumes/Scratch")
     ("ParentWholeDisk" . "disk3")
     ("RemovableMedia" . :false)
     ("TotalSize" . 500000000000)
     ("VolumeName" . "Scratch")))
  "Diskutil output for an internal APFS volume.")

(defconst unmount-test--dmg
  (unmount-test--plist
   '(("BusProtocol" . "Disk Image")
     ("DeviceIdentifier" . "disk6s1")
     ("Ejectable" . t)
     ("FilesystemName" . "hfs")
     ("Internal" . :false)
     ("MountPoint" . "/Volumes/Installer &amp; Tools")
     ("ParentWholeDisk" . "disk6")
     ("TotalSize" . 104857600)
     ("VolumeName" . "Installer &amp; Tools")))
  "Diskutil output for a mounted disk image.")

(defconst unmount-test--volumes
  `(("/Volumes/Backup" . ,unmount-test--usb)
    ("/Volumes/Archive" . ,unmount-test--usb-second-partition)
    ("/Volumes/CAMERA" . ,unmount-test--sd-card)
    ("/Volumes/Scratch" . ,unmount-test--internal)
    ("/Volumes/Installer & Tools" . ,unmount-test--dmg)
    ("/Volumes/share" . nil))
  "Fake mount points and their diskutil output.
A nil output stands for a network share that diskutil rejects.")

(defvar unmount-test--calls nil
  "Commands that the fake `unmount--call' received, oldest first.")

(defvar unmount-test--failing-targets nil
  "Targets for which the fake diskutil reports failure.")

(defun unmount-test--fake-call (program &rest args)
  "Pretend to run PROGRAM with ARGS and record the call."
  (setq unmount-test--calls
        (append unmount-test--calls (list (cons program args))))
  (pcase args
    (`("info" "-plist" ,path)
     (let ((output (cdr (assoc path unmount-test--volumes))))
       (if output
           (cons 0 output)
         (cons 1 "Could not find disk"))))
    (_
     (let ((target (car (last args))))
       (if (member target unmount-test--failing-targets)
           (cons 1 (format "Unmount of %s failed: at least one volume could not be unmounted" target))
         (cons 0 (format "%s done" target)))))))

(defmacro unmount-test--with-fakes (&rest body)
  "Run BODY with the shell, the file system, and prompts replaced."
  (declare (indent 0) (debug t))
  `(let ((unmount-test--calls nil)
         (unmount-test--failing-targets nil)
         (unmount-confirm nil)
         (unmount-force nil)
         (unmount-include-disk-images t)
         (unmount-diskutil-program "diskutil"))
     (cl-letf (((symbol-function 'unmount--call) #'unmount-test--fake-call)
               ((symbol-function 'unmount--check-system) #'ignore)
               ((symbol-function 'unmount--volume-paths)
                (lambda () (mapcar #'car unmount-test--volumes)))
               ((symbol-function 'message) #'ignore))
       ,@body)))

(defun unmount-test--action-calls ()
  "Return the recorded calls that eject or unmount, without the program."
  (seq-remove (lambda (args) (equal (car args) "info"))
              (mapcar #'cdr unmount-test--calls)))

;;;; Property list parsing

(ert-deftest unmount-test-parse-plist-types ()
  "Strings, numbers, booleans, arrays, and dicts parse correctly."
  (let ((info (unmount--parse-plist
               (concat "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>"
                       "<key>Name</key><string>Disk &amp; Co</string>"
                       "<key>Size</key><integer>42</integer>"
                       "<key>Ratio</key><real>0.5</real>"
                       "<key>Yes</key><true/>"
                       "<key>No</key><false/>"
                       "<key>Empty</key><string/>"
                       "<key>List</key><array><string>a</string><integer>1</integer></array>"
                       "<key>Inner</key><dict><key>K</key><string>V</string></dict>"
                       "</dict></plist>"))))
    (should (equal (unmount--get info "Name") "Disk & Co"))
    (should (equal (unmount--get info "Size") 42))
    (should (equal (unmount--get info "Ratio") 0.5))
    (should (eq (unmount--get info "Yes") t))
    (should (assoc "No" info))
    (should-not (unmount--get info "No"))
    (should (equal (unmount--get info "Empty") ""))
    (should (equal (unmount--get info "List") '("a" 1)))
    (should (equal (unmount--get (unmount--get info "Inner") "K") "V"))))

(ert-deftest unmount-test-parse-plist-doctype ()
  "The Apple DOCTYPE line does not stop parsing."
  (let ((info (unmount--parse-plist unmount-test--usb)))
    (should (equal (unmount--get info "VolumeName") "Backup"))
    (should (equal (unmount--get info "TotalSize") 2000398934016))))

(ert-deftest unmount-test-parse-plist-garbage ()
  "Text that is not a property list gives nil instead of an error."
  (should-not (unmount--parse-plist "Could not find disk: /Volumes/share"))
  (should-not (unmount--parse-plist ""))
  (should-not (unmount--parse-plist "<plist><dict><key>broken")))

;;;; Classification

(ert-deftest unmount-test-external-usb ()
  "A USB drive counts as external."
  (should (unmount--external-p (unmount--parse-plist unmount-test--usb))))

(ert-deftest unmount-test-external-sd-card ()
  "Removable media in an internal reader counts as external."
  (should (unmount--external-p (unmount--parse-plist unmount-test--sd-card))))

(ert-deftest unmount-test-internal-excluded ()
  "An internal fixed volume is not external."
  (should-not (unmount--external-p (unmount--parse-plist unmount-test--internal))))

(ert-deftest unmount-test-disk-image-option ()
  "Disk images follow `unmount-include-disk-images'."
  (let ((info (unmount--parse-plist unmount-test--dmg)))
    (let ((unmount-include-disk-images t))
      (should (unmount--external-p info)))
    (let ((unmount-include-disk-images nil))
      (should-not (unmount--external-p info)))))

(ert-deftest unmount-test-root-never-external ()
  "A volume mounted at the root directory is never external."
  (should-not (unmount--external-p
               '(("MountPoint" . "/") ("Internal") ("Ejectable" . t)))))

(ert-deftest unmount-test-missing-internal-key ()
  "A volume without the Internal key and without removable flags is skipped."
  (should-not (unmount--external-p '(("MountPoint" . "/Volumes/X")))))

(ert-deftest unmount-test-boot-volume-p ()
  "A link to the root directory is the boot volume."
  (let ((dir (make-temp-file "unmount-test" t)))
    (unwind-protect
        (let ((boot (expand-file-name "Macintosh HD" dir))
              (other (expand-file-name "Backup" dir)))
          (make-symbolic-link "/" boot)
          (make-directory other)
          (should (unmount--boot-volume-p boot))
          (should-not (unmount--boot-volume-p other))
          (let ((unmount-volumes-directory dir))
            (should (equal (unmount--volume-paths) (list other)))))
      (delete-directory dir t))))

(ert-deftest unmount-test-volume-paths-missing-directory ()
  "A missing volumes directory gives an empty list."
  (let ((unmount-volumes-directory "/no/such/unmount/dir"))
    (should-not (unmount--volume-paths))))

;;;; Discovery

(ert-deftest unmount-test-drives ()
  "`unmount-drives' keeps external volumes and skips the rest."
  (unmount-test--with-fakes
    (let ((drives (unmount-drives)))
      (should (equal (mapcar #'unmount-drive-name drives)
                     '("Backup" "Archive" "CAMERA" "Installer & Tools")))
      (let ((backup (car drives)))
        (should (equal (unmount-drive-device backup) "disk4s2"))
        (should (equal (unmount-drive-whole-disk backup) "disk4"))
        (should (equal (unmount-drive-mount-point backup) "/Volumes/Backup"))
        (should (equal (unmount-drive-filesystem backup) "ExFAT"))
        (should (equal (unmount-drive-protocol backup) "USB"))
        (should (equal (unmount-drive-size backup) 2000398934016))))))

(ert-deftest unmount-test-drives-without-disk-images ()
  "Disk images drop out when `unmount-include-disk-images' is nil."
  (unmount-test--with-fakes
    (let ((unmount-include-disk-images nil))
      (should-not (member "Installer & Tools"
                          (mapcar #'unmount-drive-name (unmount-drives)))))))

(ert-deftest unmount-test-drives-calls-diskutil-info ()
  "Discovery asks diskutil about every mount point."
  (unmount-test--with-fakes
    (unmount-drives)
    (should (equal (length unmount-test--calls) (length unmount-test--volumes)))
    (should (equal (car unmount-test--calls)
                   '("diskutil" "info" "-plist" "/Volumes/Backup")))))

;;;; Actions

(ert-deftest unmount-test-eject-dedupes-whole-disks ()
  "Ejecting two partitions of one disk ejects that disk once."
  (unmount-test--with-fakes
    (let ((drives (unmount-drives)))
      (setq unmount-test--calls nil)
      (should-not (unmount-eject (seq-take drives 2)))
      (should (equal (unmount-test--action-calls) '(("eject" "disk4")))))))

(ert-deftest unmount-test-unmount-uses-mount-points ()
  "Unmounting acts on each mount point."
  (unmount-test--with-fakes
    (let ((drives (unmount-drives)))
      (setq unmount-test--calls nil)
      (unmount-unmount (seq-take drives 2))
      (should (equal (unmount-test--action-calls)
                     '(("unmount" "/Volumes/Backup")
                       ("unmount" "/Volumes/Archive")))))))

(ert-deftest unmount-test-unmount-force ()
  "`unmount-force' adds the force argument."
  (unmount-test--with-fakes
    (let ((unmount-force t)
          (drive (car (unmount-drives))))
      (setq unmount-test--calls nil)
      (unmount-unmount (list drive))
      (should (equal (unmount-test--action-calls)
                     '(("unmount" "force" "/Volumes/Backup")))))))

(ert-deftest unmount-test-eject-all ()
  "`unmount-eject-all' ejects every external whole disk once."
  (unmount-test--with-fakes
    (unmount-eject-all)
    (should (equal (unmount-test--action-calls)
                   '(("eject" "disk4") ("eject" "disk5") ("eject" "disk6"))))))

(ert-deftest unmount-test-unmount-all ()
  "`unmount-unmount-all' unmounts every external volume."
  (unmount-test--with-fakes
    (unmount-unmount-all)
    (should (equal (mapcar #'cadr (unmount-test--action-calls))
                   '("/Volumes/Backup" "/Volumes/Archive" "/Volumes/CAMERA"
                     "/Volumes/Installer & Tools")))))

(ert-deftest unmount-test-failures-are-reported ()
  "A failing target comes back in the list of errors."
  (unmount-test--with-fakes
    (setq unmount-test--failing-targets '("disk5"))
    (let ((errors (unmount-eject-all)))
      (should (= (length errors) 1))
      (should (string-match-p "\\`disk5: " (car errors))))))

(ert-deftest unmount-test-confirmation-declined ()
  "Declining the prompt runs nothing."
  (unmount-test--with-fakes
    (let ((unmount-confirm t))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
        (setq unmount-test--calls nil)
        (unmount-eject (unmount-drives))
        (should-not (unmount-test--action-calls))))))

(ert-deftest unmount-test-confirmation-accepted ()
  "Accepting the prompt runs the command and names the drives."
  (unmount-test--with-fakes
    (let ((unmount-confirm t)
          (prompt nil))
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (text) (setq prompt text) t)))
        (unmount-eject (list (car (unmount-drives))))
        (should (string-match-p "Eject Backup" prompt))
        (should (equal (unmount-test--action-calls) '(("eject" "disk4"))))))))

(ert-deftest unmount-test-nothing-to-do ()
  "Acting on no drives runs nothing and returns nil."
  (unmount-test--with-fakes
    (should-not (unmount--perform 'eject nil))
    (should-not unmount-test--calls)))

(ert-deftest unmount-test-read-drives ()
  "Completion maps the chosen descriptions back to drives."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'completing-read-multiple)
               (lambda (_prompt table &rest _)
                 (list (car (nth 0 table)) (car (nth 2 table))))))
      (should (equal (mapcar #'unmount-drive-name
                             (unmount--read-drives "Eject: "))
                     '("Backup" "CAMERA"))))))

(ert-deftest unmount-test-read-drives-none-mounted ()
  "Reading drives with none mounted signals a `user-error'."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'unmount--volume-paths) #'ignore))
      (should-error (unmount--read-drives "Eject: ") :type 'user-error))))

;;;; System checks

(ert-deftest unmount-test-check-system-not-mac ()
  "Commands refuse to run outside macOS."
  (let ((system-type 'gnu/linux))
    (should-error (unmount--check-system) :type 'user-error)))

(ert-deftest unmount-test-check-system-missing-diskutil ()
  "Commands refuse to run when diskutil is missing."
  (let ((system-type 'darwin)
        (unmount-diskutil-program "unmount-no-such-program"))
    (should-error (unmount--check-system) :type 'user-error)))

(ert-deftest unmount-test-call-runs-a-program ()
  "`unmount--call' returns the exit code and trimmed output."
  (skip-unless (executable-find "echo"))
  (should (equal (unmount--call "echo" "hello") '(0 . "hello"))))

;;;; Table buffer

(ert-deftest unmount-test-list-buffer ()
  "The table lists every external drive."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'pop-to-buffer) #'ignore))
      (unmount-list-drives)
      (with-current-buffer unmount-list-buffer-name
        (unwind-protect
            (progn
              (should (eq major-mode 'unmount-list-mode))
              (should (= (length tabulated-list-entries) 4))
              (should (string-match-p "Backup" (buffer-string)))
              (should-not (string-match-p "Scratch" (buffer-string))))
          (kill-buffer))))))

(ert-deftest unmount-test-list-mark-and-eject ()
  "Marked drives are the targets of `unmount-list-eject'."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'pop-to-buffer) #'ignore))
      (unmount-list-drives)
      (with-current-buffer unmount-list-buffer-name
        (unwind-protect
            (progn
              (goto-char (point-min))
              (while (and (not (eobp))
                          (not (equal (unmount-drive-name (tabulated-list-get-id))
                                      "CAMERA")))
                (forward-line 1))
              (unmount-list-mark)
              (should (equal unmount-list--marked '("/Volumes/CAMERA")))
              (setq unmount-test--calls nil)
              (unmount-list-eject)
              (should (equal (unmount-test--action-calls) '(("eject" "disk5")))))
          (kill-buffer))))))

(ert-deftest unmount-test-list-unmark ()
  "Unmarking removes the drive from the marked set."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'pop-to-buffer) #'ignore))
      (unmount-list-drives)
      (with-current-buffer unmount-list-buffer-name
        (unwind-protect
            (progn
              (goto-char (point-min))
              (unmount-list-mark)
              (forward-line -1)
              (unmount-list-unmark)
              (should-not unmount-list--marked))
          (kill-buffer))))))

(ert-deftest unmount-test-list-unmount-at-point ()
  "Without marks, `unmount-list-unmount' acts on the drive at point."
  (unmount-test--with-fakes
    (cl-letf (((symbol-function 'pop-to-buffer) #'ignore))
      (unmount-list-drives)
      (with-current-buffer unmount-list-buffer-name
        (unwind-protect
            (progn
              (goto-char (point-min))
              (let ((mount (unmount-drive-mount-point (tabulated-list-get-id))))
                (setq unmount-test--calls nil)
                (unmount-list-unmount)
                (should (equal (unmount-test--action-calls)
                               (list (list "unmount" mount))))))
          (kill-buffer))))))

(provide 'unmount-test)

;;; unmount-test.el ends here
