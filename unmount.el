;;; unmount.el --- List, eject, and unmount external drives on macOS -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Blaine Mooers

;; Author: Blaine Mooers <blaine-mooers@ou.edu>
;; Maintainer: Blaine Mooers <blaine-mooers@ou.edu>
;; URL: https://github.com/MooersLab/unmount-el
;; Version: 0.1.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: hardware, unix, files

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

;; This package lists the external drives and removable devices that
;; macOS mounts under /Volumes, and it ejects or unmounts them from
;; inside Emacs.  The boot volume and internal volumes are never
;; listed, so they cannot be ejected by accident.
;;
;; The package asks `diskutil info -plist' about each mount point and
;; keeps the ones that sit on an external bus, on removable media, or
;; on a mounted disk image.
;;
;; Commands:
;;
;;   M-x unmount-list-drives    Show the drives in a table.
;;   M-x unmount-eject          Eject one or more drives you choose.
;;   M-x unmount-unmount        Unmount one or more drives you choose.
;;   M-x unmount-eject-all      Eject every external drive.
;;   M-x unmount-unmount-all    Unmount every external drive.
;;
;; In the table buffer, press `m' to mark, `u' to unmark, `e' to eject,
;; `k' to unmount, `E' to eject all, `K' to unmount all, `g' to refresh,
;; and RET to open the drive in Dired.
;;
;; Ejecting a volume ejects the whole physical disk that holds it, so
;; every partition on that disk goes away.  Unmounting removes only the
;; chosen volume and leaves the disk attached.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'tabulated-list)
(require 'xml)

;;;; Customization

(defgroup unmount nil
  "List, eject, and unmount external drives on macOS."
  :group 'files
  :prefix "unmount-"
  :link '(url-link :tag "Homepage" "https://github.com/MooersLab/unmount-el"))

(defcustom unmount-diskutil-program "diskutil"
  "Name or path of the macOS diskutil program."
  :type 'string)

(defcustom unmount-volumes-directory "/Volumes"
  "Directory where macOS mounts volumes."
  :type 'directory)

(defcustom unmount-confirm t
  "Non-nil means ask for confirmation before ejecting or unmounting."
  :type 'boolean)

(defcustom unmount-include-disk-images t
  "Non-nil means treat mounted disk images as external devices."
  :type 'boolean)

(defcustom unmount-force nil
  "Non-nil means force unmounting even when files are open.
Forced unmounting can lose unsaved data on the drive, so use it
with care."
  :type 'boolean)

;;;; Data

(cl-defstruct (unmount-drive (:constructor unmount-drive-create)
                             (:copier nil))
  "An external volume mounted under `unmount-volumes-directory'."
  name mount-point device whole-disk size filesystem protocol)

;;;; Property list parsing

(defun unmount--xml-text (node)
  "Return the text inside the XML NODE as one string."
  (string-trim (apply #'concat (seq-filter #'stringp (xml-node-children node)))))

(defun unmount--xml-elements (node)
  "Return the child elements of the XML NODE, skipping whitespace."
  (seq-filter #'consp (xml-node-children node)))

(defun unmount--plist-value (node)
  "Convert the property list XML NODE to a Lisp value.
A dict becomes an alist with string keys, an array becomes a list,
true becomes t, false becomes nil, and numbers become numbers."
  (pcase (xml-node-name node)
    ('dict
     (let ((children (unmount--xml-elements node))
           (alist nil))
       (while children
         (let ((key (car children))
               (value (cadr children)))
           (when (eq (xml-node-name key) 'key)
             (push (cons (unmount--xml-text key)
                         (and value (unmount--plist-value value)))
                   alist))
           (setq children (cddr children))))
       (nreverse alist)))
    ('array (mapcar #'unmount--plist-value (unmount--xml-elements node)))
    ('true t)
    ('false nil)
    ((or 'integer 'real) (string-to-number (unmount--xml-text node)))
    (_ (unmount--xml-text node))))

(defun unmount--parse-plist (text)
  "Parse the XML property list in TEXT and return its top value.
Return nil when TEXT holds no property list."
  (condition-case nil
      (with-temp-buffer
        (insert text)
        (let* ((tree (xml-parse-region (point-min) (point-max)))
               (plist (seq-find (lambda (node)
                                  (and (consp node)
                                       (eq (xml-node-name node) 'plist)))
                                tree))
               (top (and plist (car (unmount--xml-elements plist)))))
          (and top (unmount--plist-value top))))
    (error nil)))

(defun unmount--get (info key)
  "Return the value stored under KEY in the alist INFO."
  (cdr (assoc key info)))

;;;; Shell interface

(defun unmount--call (program &rest args)
  "Run PROGRAM with ARGS and return a cons of exit code and output."
  (with-temp-buffer
    (let ((code (apply #'call-process program nil t nil args)))
      (cons code (string-trim (buffer-string))))))

(defun unmount--check-system ()
  "Signal a `user-error' when not on macOS or when diskutil is missing."
  (unless (eq system-type 'darwin)
    (user-error "The unmount package works only on macOS"))
  (unless (executable-find unmount-diskutil-program)
    (user-error "Cannot find the program %s" unmount-diskutil-program)))

;;;; Discovery

(defun unmount--boot-volume-p (path)
  "Return non-nil when PATH is the boot volume.
The boot volume appears under /Volumes as a link to the root
directory."
  (equal (directory-file-name (file-truename path)) "/"))

(defun unmount--volume-paths ()
  "Return the mount points under `unmount-volumes-directory'.
The boot volume is left out."
  (when (file-directory-p unmount-volumes-directory)
    (seq-remove #'unmount--boot-volume-p
                (directory-files unmount-volumes-directory t
                                 directory-files-no-dot-files-regexp t))))

(defun unmount--volume-info (path)
  "Return the diskutil information for the volume at PATH as an alist.
Return nil when diskutil does not know the volume, as happens for
network shares."
  (let ((result (unmount--call unmount-diskutil-program "info" "-plist" path)))
    (when (eq (car result) 0)
      (unmount--parse-plist (cdr result)))))

(defun unmount--external-p (info)
  "Return non-nil when the diskutil INFO describes an external volume.
A volume counts as external when it sits on a disk that is not
internal, on removable or ejectable media, or on a disk image when
`unmount-include-disk-images' is non-nil."
  (let ((mount (unmount--get info "MountPoint")))
    (and (stringp mount)
         (not (string-empty-p mount))
         (not (equal mount "/"))
         (if (equal (unmount--get info "BusProtocol") "Disk Image")
             unmount-include-disk-images
           (or (and (assoc "Internal" info)
                    (not (unmount--get info "Internal")))
               (unmount--get info "RemovableMedia")
               (unmount--get info "Ejectable"))))))

(defun unmount--drive-from-info (path info)
  "Build an `unmount-drive' for the volume at PATH from diskutil INFO."
  (let ((device (unmount--get info "DeviceIdentifier")))
    (unmount-drive-create
     :name (or (unmount--get info "VolumeName")
               (file-name-nondirectory (directory-file-name path)))
     :mount-point (or (unmount--get info "MountPoint") path)
     :device device
     :whole-disk (or (unmount--get info "ParentWholeDisk") device)
     :size (or (unmount--get info "TotalSize") (unmount--get info "Size"))
     :filesystem (or (unmount--get info "FilesystemUserVisibleName")
                     (unmount--get info "FilesystemName"))
     :protocol (unmount--get info "BusProtocol"))))

(defun unmount-drives ()
  "Return the external drives mounted under `unmount-volumes-directory'.
Each element is an `unmount-drive' structure."
  (let (drives)
    (dolist (path (unmount--volume-paths))
      (let ((info (unmount--volume-info path)))
        (when (and info (unmount--external-p info))
          (push (unmount--drive-from-info path info) drives))))
    (nreverse drives)))

;;;; Actions

(defun unmount--format-size (size)
  "Return SIZE in bytes as a short human readable string."
  (if (numberp size)
      (file-size-human-readable size 'si " ")
    "?"))

(defun unmount--describe (drive)
  "Return a one line description of DRIVE for use in a prompt."
  (format "%s (%s, %s)"
          (unmount-drive-name drive)
          (or (unmount-drive-device drive) "?")
          (unmount--format-size (unmount-drive-size drive))))

(defun unmount--confirm-p (verb drives)
  "Ask whether to VERB the DRIVES, unless `unmount-confirm' is nil."
  (or (not unmount-confirm)
      (y-or-n-p (format "%s %s? "
                        (capitalize verb)
                        (mapconcat #'unmount-drive-name drives ", ")))))

(defun unmount--targets (action drives)
  "Return the diskutil targets for ACTION on DRIVES.
For `eject' this is the list of distinct whole disks, because
ejecting acts on a physical disk.  For `unmount' this is the list
of mount points."
  (pcase action
    ('eject (seq-uniq (delq nil (mapcar #'unmount-drive-whole-disk drives))))
    ('unmount (mapcar #'unmount-drive-mount-point drives))
    (_ (error "Unknown action %S" action))))

(defun unmount--run (action target)
  "Run diskutil to perform ACTION on TARGET.
Return nil on success and an error string on failure."
  (let* ((args (pcase action
                 ('eject (list "eject" target))
                 ('unmount (if unmount-force
                               (list "unmount" "force" target)
                             (list "unmount" target)))))
         (result (apply #'unmount--call unmount-diskutil-program args)))
    (unless (eq (car result) 0)
      (format "%s: %s" target (cdr result)))))

(defun unmount--perform (action drives)
  "Perform ACTION, either `eject' or `unmount', on DRIVES.
Return the list of error strings, which is empty on full success."
  (unmount--check-system)
  (cond
   ((null drives)
    (message "No external drives to %s" action)
    nil)
   ((not (unmount--confirm-p (symbol-name action) drives))
    (message "Canceled")
    nil)
   (t
    (let* ((targets (unmount--targets action drives))
           (errors (delq nil (mapcar (lambda (target)
                                       (unmount--run action target))
                                     targets)))
           (done (- (length targets) (length errors))))
      (if errors
          (message "Could not %s %s" action (string-join errors "; "))
        (message "%s %d %s"
                 (if (eq action 'eject) "Ejected" "Unmounted")
                 done
                 (if (= done 1) "target" "targets")))
      errors))))

(defun unmount--read-drives (prompt)
  "Read one or more external drives with completion, using PROMPT.
Return the chosen `unmount-drive' structures."
  (unmount--check-system)
  (let* ((drives (or (unmount-drives)
                     (user-error "No external drives are mounted")))
         (table (mapcar (lambda (drive) (cons (unmount--describe drive) drive))
                        drives))
         (choices (completing-read-multiple prompt table nil t nil nil
                                            (and (= (length table) 1)
                                                 (caar table)))))
    (or (delq nil (mapcar (lambda (choice) (cdr (assoc choice table))) choices))
        (user-error "No drive selected"))))

;;;###autoload
(defun unmount-eject (drives)
  "Eject the external DRIVES chosen with completion.
Separate several choices with commas.  Ejecting a volume ejects
the whole physical disk that holds it."
  (interactive (list (unmount--read-drives "Eject drive(s): ")))
  (unmount--perform 'eject drives))

;;;###autoload
(defun unmount-unmount (drives)
  "Unmount the external DRIVES chosen with completion.
Separate several choices with commas.  The disk stays attached."
  (interactive (list (unmount--read-drives "Unmount drive(s): ")))
  (unmount--perform 'unmount drives))

;;;###autoload
(defun unmount-eject-all ()
  "Eject every external drive mounted under `unmount-volumes-directory'."
  (interactive)
  (unmount--check-system)
  (unmount--perform 'eject (unmount-drives)))

;;;###autoload
(defun unmount-unmount-all ()
  "Unmount every external drive mounted under `unmount-volumes-directory'."
  (interactive)
  (unmount--check-system)
  (unmount--perform 'unmount (unmount-drives)))

;;;; Table buffer

(defconst unmount-list-buffer-name "*Unmount Drives*"
  "Name of the buffer that `unmount-list-drives' shows.")

(defvar-local unmount-list--marked nil
  "Mount points of the drives marked in the current table buffer.")

(defvar unmount-list-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map tabulated-list-mode-map)
    (define-key map (kbd "m") #'unmount-list-mark)
    (define-key map (kbd "u") #'unmount-list-unmark)
    (define-key map (kbd "e") #'unmount-list-eject)
    (define-key map (kbd "k") #'unmount-list-unmount)
    (define-key map (kbd "E") #'unmount-list-eject-all)
    (define-key map (kbd "K") #'unmount-list-unmount-all)
    (define-key map (kbd "RET") #'unmount-list-open)
    map)
  "Keymap for `unmount-list-mode'.")

(define-derived-mode unmount-list-mode tabulated-list-mode "Unmount"
  "Major mode for listing external drives mounted under /Volumes.

\\{unmount-list-mode-map}"
  (setq tabulated-list-format
        [("Name" 24 t)
         ("Device" 12 t)
         ("Size" 10 nil :right-align t)
         ("File system" 16 t)
         ("Bus" 12 t)
         ("Mount point" 0 t)])
  (setq tabulated-list-padding 2)
  (setq tabulated-list-sort-key '("Name" . nil))
  (add-hook 'tabulated-list-revert-hook #'unmount-list--refresh nil t)
  (tabulated-list-init-header))

(defun unmount-list--entry (drive)
  "Return the table entry for DRIVE."
  (list drive
        (vector (or (unmount-drive-name drive) "")
                (or (unmount-drive-device drive) "")
                (unmount--format-size (unmount-drive-size drive))
                (or (unmount-drive-filesystem drive) "")
                (or (unmount-drive-protocol drive) "")
                (or (unmount-drive-mount-point drive) ""))))

(defun unmount-list--refresh ()
  "Fill `tabulated-list-entries' with the current external drives."
  (let ((drives (unmount-drives)))
    (setq tabulated-list-entries (mapcar #'unmount-list--entry drives))
    (setq unmount-list--marked
          (seq-filter (lambda (mount)
                        (seq-find (lambda (drive)
                                    (equal (unmount-drive-mount-point drive) mount))
                                  drives))
                      unmount-list--marked))))

(defun unmount-list--retag ()
  "Show the mark on every marked line of the table."
  (save-excursion
    (goto-char (point-min))
    (while (not (eobp))
      (let ((drive (tabulated-list-get-id)))
        (when (and drive
                   (member (unmount-drive-mount-point drive) unmount-list--marked))
          (tabulated-list-put-tag "*")))
      (forward-line 1))))

(defun unmount-list--redisplay ()
  "Rebuild the table and restore each mark."
  (unmount-list--refresh)
  (tabulated-list-print t)
  (unmount-list--retag))

(defun unmount-list--drive-at-point ()
  "Return the drive on the current line, or signal a `user-error'."
  (or (tabulated-list-get-id)
      (user-error "No drive on this line")))

(defun unmount-list--selected ()
  "Return the marked drives, or the drive at point when none is marked."
  (if unmount-list--marked
      (seq-filter (lambda (entry)
                    (member (unmount-drive-mount-point entry) unmount-list--marked))
                  (mapcar #'car tabulated-list-entries))
    (list (unmount-list--drive-at-point))))

(defun unmount-list-mark ()
  "Mark the drive on the current line and move to the next line."
  (interactive)
  (let ((drive (unmount-list--drive-at-point)))
    (cl-pushnew (unmount-drive-mount-point drive) unmount-list--marked
                :test #'equal)
    (tabulated-list-put-tag "*" t)))

(defun unmount-list-unmark ()
  "Remove the mark from the drive on the current line."
  (interactive)
  (let ((drive (unmount-list--drive-at-point)))
    (setq unmount-list--marked
          (delete (unmount-drive-mount-point drive) unmount-list--marked))
    (tabulated-list-put-tag " " t)))

(defun unmount-list-eject ()
  "Eject the marked drives, or the drive at point when none is marked."
  (interactive)
  (unmount--perform 'eject (unmount-list--selected))
  (unmount-list--redisplay))

(defun unmount-list-unmount ()
  "Unmount the marked drives, or the drive at point when none is marked."
  (interactive)
  (unmount--perform 'unmount (unmount-list--selected))
  (unmount-list--redisplay))

(defun unmount-list-eject-all ()
  "Eject every external drive and refresh the table."
  (interactive)
  (unmount--perform 'eject (mapcar #'car tabulated-list-entries))
  (unmount-list--redisplay))

(defun unmount-list-unmount-all ()
  "Unmount every external drive and refresh the table."
  (interactive)
  (unmount--perform 'unmount (mapcar #'car tabulated-list-entries))
  (unmount-list--redisplay))

(defun unmount-list-open ()
  "Open the drive on the current line in Dired."
  (interactive)
  (dired (unmount-drive-mount-point (unmount-list--drive-at-point))))

;;;###autoload
(defun unmount-list-drives ()
  "Show the external drives mounted under `unmount-volumes-directory'."
  (interactive)
  (unmount--check-system)
  (let ((buffer (get-buffer-create unmount-list-buffer-name)))
    (with-current-buffer buffer
      (unmount-list-mode)
      (unmount-list--redisplay)
      (unless tabulated-list-entries
        (message "No external drives are mounted")))
    (pop-to-buffer buffer)))

(provide 'unmount)

;;; unmount.el ends here
