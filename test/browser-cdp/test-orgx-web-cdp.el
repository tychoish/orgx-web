;;; test-orgx-web-cdp.el --- Pure-Elisp CDP E2E suite for orgx-web -*- lexical-binding: t; -*-

;;; Commentary:
;; End-to-end browser suite for `orgx-web' (`/capture') and `orgx-agenda'
;; (`/agenda'), driven by `cdp.el' and `webx-test-cdp'.

;;; Code:

(require 'ert)
(require 'cdp)
(require 'webx-test-cdp)

(defvar orgx-web-cdp--root
  (expand-file-name "../.." (file-name-directory (or load-file-name buffer-file-name)))
  "Root directory of the orgx-web repository.")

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
  (dolist (spec '(("/capture/" 320 740)
                  ("/agenda/?span=day&date=2026-12-30" 390 844)))
    (pcase-let ((`(,path ,w ,h) spec))
      (cdp-with-context (page tr :viewport (list w h))
        (cdp-page-goto page (concat origin path))
        (cdp-page-expect-visible page "body")
        (should (eq (cdp-page-eval page "document.documentElement.scrollWidth <= innerWidth") t))
        (should-not (cdp-page-errors page))))))

(ert-deftest orgx-web-cdp-e2e ()
  "Run orgx-web and orgx-agenda browser E2E tests via cdp.el."
  (skip-unless (webx-test-cdp-chrome-available-p))
  (webx-test-cdp-with-fixture
      ((tr base origin)
       :root orgx-web-cdp--root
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
