;;; orgx-web-paths.el --- Shared Org path security and app prefix helpers -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Centralizes allowed Org root discovery, symlink-safe `.org' path
;; validation, and sibling `webx-apps' prefix lookup shared by Capture
;; and Agenda apps.

;;; Code:

(require 'seq)
(require 'subr-x)
(require 'webx-apps)

(defvar orgx-web-task-files)

(defun orgx-web-paths-allowed-roots (&optional extra-roots)
  "Return deduplicated true directory paths for allowed Org roots.
Includes `org-directory', `denote-directory', and any existing
directories in EXTRA-ROOTS."
  (let ((roots nil)
        (candidates (append (list (and (boundp 'org-directory) org-directory)
                                  (and (boundp 'denote-directory) denote-directory))
                            extra-roots)))
    (dolist (dir candidates)
      (when (and (stringp dir)
                 (not (string-empty-p dir))
                 (file-directory-p dir))
        (push (file-truename dir) roots)))
    (delete-dups (nreverse roots))))

(defun orgx-web-paths-agenda-files (&optional files)
  "Return readable `.org' file paths expanded from FILES or `org-agenda-files'.
Handles list entries naming files or directories; missing entries are
skipped cleanly."
  (let* ((raw (cond
               (files files)
               ((and (boundp 'org-agenda-files) (listp org-agenda-files))
                org-agenda-files)
               ((and (boundp 'org-agenda-files) (stringp org-agenda-files)
                     (file-readable-p org-agenda-files))
                (with-temp-buffer
                  (insert-file-contents org-agenda-files)
                  (split-string (buffer-string) "\n" t)))
               (t nil)))
         (expanded nil))
    (dolist (entry raw)
      (when (and (stringp entry) (not (string-empty-p entry)))
        (let ((path (expand-file-name entry)))
          (cond
           ((file-directory-p path)
            (dolist (child (directory-files path t "\\.org\\'" t))
              (when (and (file-readable-p child) (not (file-directory-p child)))
                (push child expanded))))
           ((and (string-suffix-p ".org" path) (file-readable-p path))
            (push path expanded))))))
    (delete-dups (nreverse expanded))))

(defun orgx-web-paths--allowed-file-truenames (extra-files)
  "Return deduplicated true paths for explicitly allowed Org files."
  (let* ((configured (and (boundp 'orgx-web-task-files) orgx-web-task-files))
         (agenda (orgx-web-paths-agenda-files))
         (all (append extra-files configured agenda)))
    (thread-last all
                 (seq-filter (lambda (f)
                               (and (stringp f) (not (string-empty-p f)))))
                 (seq-map (lambda (f) (file-truename (expand-file-name f))))
                 (delete-dups))))

(defun orgx-web-paths-validate-org-path (path &optional extra-files extra-roots)
  "Validate that PATH is an allowed `.org' file and return its true path.
Checks that PATH is a non-empty string ending in `.org', resolves
symlinks via `file-truename', and verifies the target matches an entry
in EXTRA-FILES, `orgx-web-task-files', or `org-agenda-files', or lies
within `org-directory', `denote-directory', or EXTRA-ROOTS."
  (unless (and (stringp path) (not (string-empty-p (string-trim path))))
    (user-error "Missing target file"))
  (let* ((expanded (expand-file-name path))
         (true-path (file-truename expanded)))
    (unless (and (string-suffix-p ".org" expanded)
                 (string-suffix-p ".org" true-path))
      (user-error "Target must be an .org file: %s" path))
    (let ((allowed-files (orgx-web-paths--allowed-file-truenames extra-files))
          (allowed-roots (orgx-web-paths-allowed-roots extra-roots)))
      (unless (or (member true-path allowed-files)
                  (seq-some (lambda (root)
                              (file-in-directory-p true-path root))
                            allowed-roots))
        (user-error "Path is outside allowed Org roots: %s" path)))
    true-path))

(defun orgx-web-paths-app-prefix (app-name)
  "Return the mount prefix for enabled webx app APP-NAME, or empty string."
  (or (when-let* ((app (webx-apps-get app-name)))
        (and (webx-app-enabled-p app)
             (string-remove-suffix "/" (webx-app-prefix app))))
      ""))

(provide 'orgx-web-paths)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-paths.el ends here
