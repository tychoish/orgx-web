;;; test-orgx-web-cdp.el --- Pure-Elisp CDP E2E suite for orgx-web -*- lexical-binding: t; -*-

;;; Commentary:
;; End-to-end browser suite for `orgx-web' (`/capture') and `orgx-agenda'
;; (`/agenda'), driven by `cdp.el' and `webx-test-cdp'.

;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'cdp)
(require 'webx-test-cdp)

(declare-function orgx-web-agenda-register "orgx-web-agenda" ())
(declare-function orgx-web-register "orgx-web" ())
(declare-function orgx-web-shell--ensure-session-for-buffer "orgx-web-shell" (shell buf))
(declare-function orgx-web-shell-create "orgx-web-shell" ())
(declare-function orgx-web-shell-new-buffer "orgx-web-shell" (&rest args))

(defvar org-agenda-custom-commands)
(defvar org-agenda-files)
(defvar org-directory)
(defvar orgx-capture-shell-default-file)
(defvar orgx-capture-shell-default-headline)
(defvar orgx-capture-shell-target-directory-alist)
(defvar orgx-web-agenda-async-mode)
(defvar orgx-web-allow-task-mutations)
(defvar orgx-web-shell--controller)
(defvar orgx-web-task-files)

(defvar orgx-web-cdp--root
  (expand-file-name "../.." (file-name-directory (or load-file-name buffer-file-name)))
  "Root directory of the orgx-web repository.")

(defun orgx-web-cdp--fixture-setup (directory)
  "Configure isolated Org fixtures in DIRECTORY and register orgx-web apps."
  (let ((org-file (expand-file-name "tasks.org" directory)))
    (with-temp-file org-file
      (insert "* Inbox\n"
              "** TODO Existing task :work:\n"
              "SCHEDULED: <2026-12-30 Wed>\n"
              ":PROPERTIES:\n:CUSTOM_ID: ox-task-1\n:END:\n"
              "Task detail body.\n"))
    (setq org-directory directory
          org-agenda-files (list org-file)
          org-agenda-custom-commands '(("dt" "Custom TODOs" todo "TODO" nil))
          orgx-web-task-files (list org-file)
          orgx-web-allow-task-mutations t
          orgx-web-agenda-async-mode 'sync
          orgx-capture-shell-default-file org-file
          orgx-capture-shell-default-headline "Inbox"
          orgx-capture-shell-target-directory-alist nil)
    (let* ((shell (orgx-web-shell-create))
           (buf (orgx-web-shell-new-buffer :file org-file :headline "Inbox"))
           (sid (orgx-web-shell--ensure-session-for-buffer shell buf)))
      (setq orgx-web-shell--controller shell)
      (aset shell (cl-struct-slot-offset 'webx-shell 'active-session-id) sid)))
  (orgx-web-register)
  (orgx-web-agenda-register))

(defun ox-cdp--test-capture-shell (tr _base origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat origin "/capture/"))
    (cdp-page-expect-visible page "#ox-app")
    (cdp-page-expect-visible page "#ox-shell-form")
    (cdp-page-expect-text page "#ox-tasks-tree" "Existing task" :contains t)
    (cdp-page-click page "#ox-open-form-btn")
    (cdp-page-expect-visible page "#ox-capture-form")
    (cdp-page-fill page "#ox-form-title" "CDP captured item")
    (cdp-page-fill page "#ox-form-body" "Created from browser")
    (let ((waiter (cdp-page-start-response-waiter
                   page (lambda (r) (string-match-p "/capture/api/form"
                                                    (plist-get r :url))))))
      (cdp-page-click page "#ox-form-submit")
      (let ((resp (funcall waiter)))
        (should (<= 200 (plist-get resp :status) 299))))
    (cdp-page-expect-text page "#ox-tasks-tree" "CDP captured item" :contains t)
    (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))
    (should-not (cdp-page-errors page))))

(defun ox-cdp--test-agenda-view (tr _base origin)
  (cdp-with-context (page tr :viewport '(1280 800))
    (cdp-page-goto page (concat origin "/agenda/?span=day&date=2026-12-30"))
    (cdp-page-expect-visible page "#oa-app")
    (cdp-page-expect-text page "#oa-stream" "Existing task" :contains t)
    (cdp-page-click page "#oa-toggle-filter-btn")
    (cdp-page-expect-visible page "#oa-filter-popover")
    (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))
    (should-not (cdp-page-errors page))))

(defun ox-cdp--test-mobile-responsive (tr _base origin)
  (dolist (path '("/capture/" "/agenda/?span=day&date=2026-12-30"))
    (cdp-with-context (page tr :viewport '(320 740))
      (cdp-page-goto page (concat origin path))
      (cdp-page-expect-visible page "body")
      (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))
      (should-not (cdp-page-errors page)))))

(ert-deftest orgx-web-cdp-e2e ()
  "Run orgx-web and orgx-agenda browser E2E tests via cdp.el."
  (skip-unless (webx-test-cdp-chrome-available-p))
  (webx-test-cdp-with-fixture
      ((tr base origin)
       :root orgx-web-cdp--root
       :setup-fn 'orgx-web-cdp--fixture-setup
       :requires '(orgx-web orgx-web-agenda)
       :prefix "/capture"
       :daemon-prefix "ox-cdp")
    (webx-test-cdp-run-cases
     "orgx-web CDP E2E"
     '(("capture-shell" ox-cdp--test-capture-shell)
       ("agenda-view" ox-cdp--test-agenda-view)
       ("mobile-responsive" ox-cdp--test-mobile-responsive))
     tr base origin)))

(provide 'test-orgx-web-cdp)
;;; test-orgx-web-cdp.el ends here
