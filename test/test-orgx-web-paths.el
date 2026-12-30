;;; test-orgx-web-paths.el --- ERT tests for orgx-web-paths and hooks -*- lexical-binding: t; -*-

;;; Commentary:
;; Verifies symlink-safe Org path validation, `org-agenda-files' inclusion,
;; app prefix lookup, and ref-counted save-hook lifecycle.

;;; Code:

(require 'ert)
(require 'orgx-web-paths)
(require 'orgx-web-tasks)

(ert-deftest test-orgx-web-paths-validates-roots-symlinks-and-agenda-files ()
  (let* ((root (make-temp-file "oxp-root-" t))
         (agenda-dir (make-temp-file "oxp-agenda-" t))
         (outside (make-temp-file "oxp-out-" t))
         (in-root (expand-file-name "notes.org" root))
         (in-agenda (expand-file-name "tasks.org" agenda-dir))
         (out-org (expand-file-name "secret.org" outside))
         (non-org (expand-file-name "readme.txt" root))
         (sym-out (expand-file-name "escape.org" root))
         (org-directory root)
         (denote-directory nil)
         (org-agenda-files (list agenda-dir))
         (orgx-web-task-files nil))
    (unwind-protect
        (progn
          (with-temp-file in-root (insert "* Root\n"))
          (with-temp-file in-agenda (insert "* Agenda\n"))
          (with-temp-file out-org (insert "* Secret\n"))
          (with-temp-file non-org (insert "text\n"))
          (make-symbolic-link out-org sym-out)
          (should (equal (orgx-web-paths-validate-org-path in-root)
                         (file-truename in-root)))
          (should (equal (orgx-web-paths-validate-org-path in-agenda)
                         (file-truename in-agenda)))
          (should-error (orgx-web-paths-validate-org-path non-org)
                        :type 'user-error)
          (should-error (orgx-web-paths-validate-org-path out-org)
                        :type 'user-error)
          (should-error (orgx-web-paths-validate-org-path sym-out)
                        :type 'user-error)
          (should-error (orgx-web-paths-validate-org-path "")
                        :type 'user-error)
          (should (equal (orgx-web-paths-validate-org-path out-org (list out-org))
                         (file-truename out-org))))
      (ignore-errors (delete-directory root t))
      (ignore-errors (delete-directory agenda-dir t))
      (ignore-errors (delete-directory outside t)))))

(ert-deftest test-orgx-web-tasks-refcounted-hooks-and-agenda-broadcast ()
  (let ((orig-installed orgx-web-tasks--hooks-installed)
        (orig-refcount orgx-web-tasks--hooks-refcount)
        (orig-hub orgx-web-tasks--hub)
        (orig-hooks orgx-web-tasks--invalidation-hooks)
        (events nil)
        (invalidated nil))
    (unwind-protect
        (progn
          (setq orgx-web-tasks--hooks-installed nil
                orgx-web-tasks--hooks-refcount 0
                orgx-web-tasks--invalidation-hooks nil)
          (orgx-web-tasks-set-hub (webx-ws-hub-create))
          (orgx-web-tasks-add-invalidation-hook (lambda (f) (push f invalidated)))
          (orgx-web-tasks-install-hooks)
          (orgx-web-tasks-install-hooks)
          (should (= orgx-web-tasks--hooks-refcount 2))
          (should orgx-web-tasks--hooks-installed)
          (orgx-web-tasks-remove-hooks)
          (should (= orgx-web-tasks--hooks-refcount 1))
          (should orgx-web-tasks--hooks-installed)
          (should (memq #'orgx-web-tasks--after-save after-save-hook))
          (cl-letf (((symbol-function 'webx-ws-broadcast)
                     (lambda (_hub topic payload)
                       (push (cons topic payload) events))))
            (orgx-web-tasks-invalidate "/tmp/sample.org" t))
          (should (equal invalidated '("/tmp/sample.org")))
          (should (assoc "tasks" events))
          (should (assoc "agenda" events))
          (should (equal (plist-get (cdr (assoc "agenda" events)) :type)
                         "agenda:updated"))
          (orgx-web-tasks-remove-hooks)
          (should (= orgx-web-tasks--hooks-refcount 0))
          (should-not orgx-web-tasks--hooks-installed)
          (should-not (memq #'orgx-web-tasks--after-save after-save-hook)))
      (setq orgx-web-tasks--hooks-installed orig-installed
            orgx-web-tasks--hooks-refcount orig-refcount
            orgx-web-tasks--hub orig-hub
            orgx-web-tasks--invalidation-hooks orig-hooks)
      (unless orig-installed
        (remove-hook 'after-save-hook #'orgx-web-tasks--after-save)))))

(provide 'test-orgx-web-paths)
;;; test-orgx-web-paths.el ends here
