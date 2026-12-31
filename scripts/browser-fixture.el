;;; browser-fixture.el --- Owned browser test server for orgx-web -*- lexical-binding: t; -*-
;;; Commentary:
;; Invoked by browser test runners (`--fg-daemon=<name>` preferred so Emacs
;; ignores SIGPIPE natively); uses an isolated temporary Org directory.
;;; Code:
(require 'package)
(require 'seq)
(when-let* ((directory (getenv "WEBX_TEST_PACKAGE_DIRECTORY")))
  (setq package-user-dir directory))
(package-initialize)
(seq-do (lambda (directory)
          (when (file-directory-p directory) (add-to-list 'load-path directory)))
        (list (expand-file-name ".ci-webx" default-directory)
              (expand-file-name "~/src/webx.el")))
(add-to-list 'load-path default-directory)
(require 'webx-test-cdp)
(webx-test-cdp-assert-sigpipe-ignored "scripts/browser-fixture.el")
(require 'orgx-web)
(require 'orgx-web-agenda)

(let* ((dir (getenv "WEBX_TEST_DIRECTORY"))
       (org-file (expand-file-name "tasks.org" dir)))
  (with-temp-file org-file
    (insert "* Inbox\n"
            "** TODO Existing task :work:\n"
            "SCHEDULED: <2026-12-30 Wed>\n"
            ":PROPERTIES:\n:CUSTOM_ID: ox-task-1\n:END:\n"
            "Task detail body.\n"))
  (setq org-directory dir)
  (setq org-agenda-files (list org-file))
  (setq org-agenda-custom-commands '(("dt" "Custom TODOs" todo "TODO" nil)))
  (setq orgx-web-task-files (list org-file))
  (setq orgx-web-allow-task-mutations t)
  (setq orgx-web-agenda-async-mode 'sync)
  (setq orgx-capture-shell-default-file org-file)
  (setq orgx-capture-shell-default-headline "Inbox")
  (setq orgx-capture-shell-target-directory-alist nil)
  (let* ((shell (orgx-web-shell-create))
         (buf (orgx-web-shell-new-buffer :file org-file :headline "Inbox"))
         (sid (orgx-web-shell--ensure-session-for-buffer shell buf)))
    (setq orgx-web-shell--controller shell)
    (setf (webx-shell-active-session-id shell) sid)))

(orgx-web-register)
(orgx-web-agenda-register)
(webx-apps-start :host "127.0.0.1"
                 :port (string-to-number (or (getenv "WEBX_TEST_PORT") "0"))
                 :mode 'local-only)
(write-region (number-to-string (webx-server-port webx-apps--server)) nil
              (getenv "WEBX_TEST_READY") nil 'silent)
(unless (daemonp)
  (while t (accept-process-output nil 0.05)))
