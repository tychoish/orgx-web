;;; test-orgx-web-agenda-model.el --- ERT tests for orgx-web-agenda-model -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests view catalog classification, ACR history ranking, headless
;; agenda rendering, buffer/window isolation, warnings, and cache
;; invalidation.

;;; Code:

(require 'ert)
(require 'map)
(require 'orgx-web-agenda-model)

(defun test-orgx-web-agenda-model--with-fixtures (fn)
  "Run FN with temp Org agenda fixtures and isolated agenda state."
  (let* ((dir (make-temp-file "ox-agenda-" t))
         (file-a (expand-file-name "work.org" dir))
         (missing (expand-file-name "missing.org" dir))
         (org-directory dir)
         (denote-directory nil)
         (org-agenda-files (list file-a))
         (org-agenda-custom-commands
          `(("dt" "Custom Work TODOs" todo "TODO"
             ((org-agenda-overriding-header "Work Queue")))
            ("dc" "Combined"
             ((agenda "" ((org-agenda-span 'day)))
              (todo "NEXT" ((org-agenda-overriding-header "Next Up"))))
             ((org-agenda-files (quote (,file-a)))))
            ("dq" "Questions" tags-todo "question"
             ((org-agenda-skip-function
               (lambda ()
                 (when (member "answered" (org-get-tags))
                   (or (outline-next-heading) (point-max)))))))))
         (orgx-web-agenda-default-tabs nil)
         (orgx-web-agenda-default-tab-count 4)
         (orgx-web-agenda-hidden-views nil)
         (orgx-web-agenda-default-view nil)
         (orgx-web-agenda-cache-max-entries 16)
         (annotated-completing-read-history (make-hash-table :test #'eq)))
    (with-temp-file file-a
      (insert "#+TODO: TODO NEXT | DONE\n"
              "* TODO Ship feature :work:\n"
              "SCHEDULED: <2026-12-30 Wed>\n"
              ":PROPERTIES:\n:CUSTOM_ID: ship-1\n:END:\n"
              "Detailed body text.\n"
              "* NEXT Review PR :code:\n"
              "* TODO Open question :question:\n"
              "* TODO Closed question :question:answered:\n"))
    (orgx-web-agenda-clear-cache)
    (unwind-protect
        (funcall fn file-a missing)
      (orgx-web-agenda-clear-cache)
      (dolist (f (list file-a))
        (when-let* ((b (get-file-buffer f)))
          (with-current-buffer b (set-buffer-modified-p nil))
          (kill-buffer b)))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest test-orgx-web-agenda-model-acr-history-ranking ()
  (test-orgx-web-agenda-model--with-fixtures
   (lambda (_file-a _missing)
     ;; Empty history falls back to built-ins.
     (should (equal (orgx-web-agenda-default-tabs) '("a" "t" "m" "s")))
     ;; Frequency beats recency; recency breaks ties; unknown/hidden ignored.
     (setf (map-elt annotated-completing-read-history 'orgx-agenda-view)
           '("dq: Questions"
             "zz: Removed"
             "dt : Custom Work TODOs"
             "dc: Combined"
             "dc: Combined"
             "dt: Custom Work TODOs"
             "t : All TODOs"))
     (should (equal (orgx-web-agenda-default-tabs) '("dt" "dc" "dq" "t")))
     ;; Explicit override wins and filters unknown keys.
     (let ((orgx-web-agenda-default-tabs '("dc" "nope" "a")))
       (should (equal (orgx-web-agenda-default-tabs) '("dc" "a"))))
     ;; Hidden views excluded from catalog and ranking.
     (let ((orgx-web-agenda-hidden-views '("dt")))
       (should-not (orgx-web-agenda-find-view "dt"))
       (should (equal (orgx-web-agenda-default-tabs) '("dc" "dq" "t" "a")))))))

(ert-deftest test-orgx-web-agenda-model-unbound-history-fallback ()
  (test-orgx-web-agenda-model--with-fixtures
   (lambda (_file-a _missing)
     (makunbound 'annotated-completing-read-history)
     (should (equal (orgx-web-agenda-default-tabs) '("a" "t" "m" "s"))))))

(ert-deftest test-orgx-web-agenda-model-renders-builtin-and-custom-headlessly ()
  (test-orgx-web-agenda-model--with-fixtures
   (lambda (file-a _missing)
     (let* ((before-bufs (buffer-list))
            (day-snap (orgx-web-agenda-render-view "a" :span "day" :date "2026-12-30"))
            (todo-snap (orgx-web-agenda-render-view "t" :date "2026-12-30"))
            (block-snap (orgx-web-agenda-render-view "dc" :span "day" :date "2026-12-30"))
            (q-snap (orgx-web-agenda-render-view "dq" :date "2026-12-30"))
            (after-bufs (buffer-list)))
       ;; No leaked private agenda scratch buffers.
       (should-not (seq-some (lambda (b)
                               (string-prefix-p " *orgx-web-agenda-" (buffer-name b)))
                             after-bufs))
       (should-not (seq-some (lambda (b)
                               (and (not (memq b before-bufs))
                                    (string-prefix-p "*Org Agenda*" (buffer-name b))))
                             after-bufs))
       (should (>= (plist-get day-snap :totalCount) 1))
       (should (>= (plist-get todo-snap :totalCount) 4))
       (should (>= (length (plist-get block-snap :sections)) 2))
       ;; Skip function excluded answered question.
       (let ((q-titles (mapcan (lambda (sec)
                                 (seq-map (lambda (i) (plist-get i :title))
                                          (append (plist-get sec :items) nil)))
                               (append (plist-get q-snap :sections) nil))))
         (should (member "Open question" q-titles))
         (should-not (member "Closed question" q-titles)))
       ;; Entry detail extracts body and drawers.
       (let ((detail (orgx-web-agenda-entry-detail file-a '(:id "ship-1"))))
         (should (equal (plist-get detail :customId) "ship-1"))
         (should (string-match-p "Detailed body text" (plist-get detail :body))))))))

(ert-deftest test-orgx-web-agenda-model-warnings-and-validation ()
  (test-orgx-web-agenda-model--with-fixtures
   (lambda (file-a missing)
     (let ((org-agenda-files (list file-a missing)))
       (let ((snap (orgx-web-agenda-render-view "t" :date "2026-12-30")))
         (should (seq-some (lambda (w) (string-search "missing.org" w))
                           (append (plist-get snap :warnings) nil)))))
     (should-error (orgx-web-agenda-render-view "nope") :type 'orgx-web-agenda-not-found)
     (should-error (orgx-web-agenda-render-view "a" :span "decade") :type 'user-error)
     (should-error (orgx-web-agenda-render-view "a" :date "not-a-date") :type 'user-error))))

(ert-deftest test-orgx-web-agenda-model-caches-and-invalidates ()
  (test-orgx-web-agenda-model--with-fixtures
   (lambda (_file-a _missing)
     (let ((first (orgx-web-agenda-render-view "t" :date "2026-12-30"))
           (second (orgx-web-agenda-render-view "t" :date "2026-12-30")))
       (should (eq first second))
       (orgx-web-agenda-clear-cache)
       (should (= (map-length orgx-web-agenda--cache) 0))))))

(provide 'test-orgx-web-agenda-model)
;;; test-orgx-web-agenda-model.el ends here
