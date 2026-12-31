;;; test-orgx-web-tasks.el --- ERT tests for orgx-web-tasks -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests AST parsing, drawer extraction, mtime caching, session-capture
;; markers, and TODO state transitions in `orgx-web-tasks'.

;;; Code:

(require 'ert)
(require 'orgx-web-tasks)

(defun test-orgx-web-tasks--with-temp-org (content fn)
  "Write CONTENT to a temp Org file and call FN with its path."
  (let ((file (make-temp-file "orgx-web-tasks-" nil ".org")))
    (unwind-protect
        (progn
          (with-temp-file file (insert content))
          (orgx-web-tasks-clear-session-captures file)
          (orgx-web-tasks-invalidate file)
          (funcall fn file))
      (when-let* ((buf (get-file-buffer file)))
        (with-current-buffer buf (set-buffer-modified-p nil))
        (kill-buffer buf))
      (ignore-errors (delete-file file)))))

(ert-deftest test-orgx-web-tasks-parses-nested-tree-and-drawers ()
  (test-orgx-web-tasks--with-temp-org
   "#+TODO: TODO INPROGRESS | DONE\n* TODO Projects :work:\n:PROPERTIES:\n:CUSTOM_ID: proj-root\n:END:\nProject body.\n** INPROGRESS Ship orgx-web :emacs:web:\n:LOGBOOK:\n- Started today\n:END:\nSubtask detail.\n"
   (lambda (file)
     (let* ((tree (orgx-web-tasks-tree file))
            (headings (plist-get tree :headings))
            (root (aref headings 0))
            (child (aref (plist-get root :children) 0))
            (root-drawers (plist-get root :drawers))
            (child-drawers (plist-get child :drawers)))
       (should (= (length headings) 1))
       (should (equal (plist-get root :title) "Projects"))
       (should (equal (plist-get root :todo) "TODO"))
       (should (equal (plist-get root :customId) "proj-root"))
       (should (equal (plist-get root :tags) ["work"]))
       (should (string-match-p "Project body" (plist-get root :body)))
       (should (= (length root-drawers) 1))
       (should (equal (plist-get (aref root-drawers 0) :name) "PROPERTIES"))
       (should (equal (plist-get child :headlinePath) "Projects/Ship orgx-web"))
       (should (equal (plist-get child :tags) ["emacs" "web"]))
       (should (= (length child-drawers) 1))
       (should (equal (plist-get (aref child-drawers 0) :name) "LOGBOOK"))))))

(ert-deftest test-orgx-web-tasks-marks-session-captures ()
  (test-orgx-web-tasks--with-temp-org
   "* Tasks\n** TODO Buy milk\n** TODO Write docs\n"
   (lambda (file)
     (orgx-web-tasks-record-capture file "Buy milk")
     (let* ((snap (orgx-web-tasks-snapshot (list file)))
            (fentry (aref (plist-get snap :files) 0))
            (tasks (aref (plist-get fentry :headings) 0))
            (children (plist-get tasks :children)))
       (should (eq (plist-get (aref children 0) :sessionCaptured) t))
       (should (eq (plist-get (aref children 1) :sessionCaptured) :false))))))

(ert-deftest test-orgx-web-tasks-set-todo-updates-file ()
  (test-orgx-web-tasks--with-temp-org
   "* Tasks\n** TODO First item\n:PROPERTIES:\n:CUSTOM_ID: first-item\n:END:\n"
   (lambda (file)
     (let ((res (orgx-web-tasks-set-todo
                 file '(:customId "first-item") "DONE")))
       (should (equal (plist-get res :todo) "DONE"))
       (let ((reloaded (with-temp-buffer
                         (insert-file-contents file)
                         (buffer-string))))
         (should (string-match-p "\\*\\* DONE First item" reloaded)))))))

(ert-deftest test-orgx-web-tasks-caches-by-mtime ()
  (test-orgx-web-tasks--with-temp-org
   "* TODO Alpha\n"
   (lambda (file)
     (let ((first (orgx-web-tasks-tree file))
           (second (orgx-web-tasks-tree file)))
       (should (equal (plist-get first :headings)
                      (plist-get second :headings)))
       (should (map-elt orgx-web-tasks--cache (expand-file-name file)))))))

(ert-deftest test-orgx-web-tasks-exact-session-captured-match ()
  (test-orgx-web-tasks--with-temp-org
   "* Tasks\n** TODO Test\n** TODO Testing suite\n"
   (lambda (file)
     (orgx-web-tasks-record-capture file "Test")
     (let* ((snap (orgx-web-tasks-snapshot (list file)))
            (fentry (aref (plist-get snap :files) 0))
            (tasks (aref (plist-get fentry :headings) 0))
            (children (plist-get tasks :children)))
       (should (eq (plist-get (aref children 0) :sessionCaptured) t))
       (should (eq (plist-get (aref children 1) :sessionCaptured) :false))))))

(ert-deftest test-orgx-web-tasks-set-todo-rejects-invalid-keyword ()
  (test-orgx-web-tasks--with-temp-org
   "#+TODO: TODO DONE\n* TODO Item\n:PROPERTIES:\n:CUSTOM_ID: item-1\n:END:\n"
   (lambda (file)
     (should-error
      (orgx-web-tasks-set-todo file '(:customId "item-1") "BOGUS")
      :type 'user-error))))

(ert-deftest test-orgx-web-tasks-set-todo-cycles-with-fast-selection ()
  (test-orgx-web-tasks--with-temp-org
   "#+TODO: NEXT(n) INPROG(i) | DONE(d)\n* NEXT Custom item\n:PROPERTIES:\n:CUSTOM_ID: cust-1\n:END:\n"
   (lambda (file)
     (let ((org-use-fast-todo-selection t)
           (org-log-done 'time))
       (let ((res (orgx-web-tasks-set-todo file '(:customId "cust-1") nil)))
         (should (equal (plist-get res :todo) "INPROG"))
         (should-not (get-file-buffer file)))))))

(ert-deftest test-orgx-web-tasks-set-todo-rejects-dirty-buffer ()
  (test-orgx-web-tasks--with-temp-org
   "* TODO Dirty item\n:PROPERTIES:\n:CUSTOM_ID: dirty-1\n:END:\n"
   (lambda (file)
     (let ((buf (find-file-noselect file t)))
       (with-current-buffer buf
         (goto-char (point-max))
         (insert "unsaved edit\n"))
       (should-error
        (orgx-web-tasks-set-todo file '(:customId "dirty-1") "DONE")
        :type 'user-error)))))

(ert-deftest test-orgx-web-tasks-set-todo-single-broadcast-with-hooks ()
  (test-orgx-web-tasks--with-temp-org
   "* TODO Broadcast item\n:PROPERTIES:\n:CUSTOM_ID: bcast-1\n:END:\n"
   (lambda (file)
     (let ((orig-hooks orgx-web-tasks--hooks-installed)
           (orig-hub orgx-web-tasks--hub)
           (events nil))
       (unwind-protect
           (progn
             (orgx-web-tasks-set-hub (webx-ws-hub-create))
             (orgx-web-tasks-install-hooks)
             (cl-letf (((symbol-function 'webx-ws-broadcast)
                        (lambda (_hub topic payload)
                          (push (cons topic payload) events))))
               (orgx-web-tasks-set-todo file '(:customId "bcast-1") "DONE"))
             (let ((task-events (seq-filter (lambda (e) (equal (car e) "tasks")) events))
                   (agenda-events (seq-filter (lambda (e) (equal (car e) "agenda")) events)))
               (should (= (length task-events) 1))
               (should (equal (plist-get (cdar task-events) :type) "tasks:updated"))
               (should (= (length agenda-events) 1))
               (should (equal (plist-get (cdar agenda-events) :type) "agenda:updated")))
             (should-not (get-file-buffer file)))
         (orgx-web-tasks-set-hub orig-hub)
         (unless orig-hooks
           (orgx-web-tasks-remove-hooks)))))))

(ert-deftest test-orgx-web-tasks-delete-entry-and-errors ()
  (test-orgx-web-tasks--with-temp-org
   "* Tasks\n** TODO Keep me\n** TODO Remove me\n:PROPERTIES:\n:CUSTOM_ID: rm-1\n:END:\nBody to remove.\n*** Child note\n** TODO After me\n"
   (lambda (file)
     (let ((res (orgx-web-tasks-delete-entry file '(:id "rm-1"))))
       (should (eq (plist-get res :ok) t))
       (should (equal (plist-get res :title) "Remove me"))
       (let ((reloaded (with-temp-buffer
                         (insert-file-contents file)
                         (buffer-string))))
         (should (string-search "Keep me" reloaded))
         (should (string-search "After me" reloaded))
         (should-not (string-search "Remove me" reloaded))
         (should-not (string-search "Body to remove" reloaded))
         (should-not (string-search "Child note" reloaded))))
     (should-error
      (orgx-web-tasks-delete-entry file '(:id "rm-1"))
      :type 'orgx-web-tasks-not-found))))

(ert-deftest test-orgx-web-tasks-delete-entry-rejects-dirty-buffer ()
  (test-orgx-web-tasks--with-temp-org
   "* TODO Dirty item\n:PROPERTIES:\n:CUSTOM_ID: dirty-del-1\n:END:\n"
   (lambda (file)
     (let ((buf (find-file-noselect file t)))
       (with-current-buffer buf
         (goto-char (point-max))
         (insert "unsaved edit\n"))
       (should-error
        (orgx-web-tasks-delete-entry file '(:id "dirty-del-1"))
        :type 'user-error)))))

(ert-deftest test-orgx-web-tasks-delete-entry-reverts-stale-clean-buffer ()
  (test-orgx-web-tasks--with-temp-org
   "* TODO Old item\n:PROPERTIES:\n:CUSTOM_ID: stale-1\n:END:\n"
   (lambda (file)
     (let ((buf (find-file-noselect file t)))
       (should-not (buffer-modified-p buf))
       ;; Simulate external rewrite on disk without modifying the Emacs buffer.
       (with-temp-file file
         (insert "* TODO New item\n:PROPERTIES:\n:CUSTOM_ID: stale-2\n:END:\n"))
       (let ((res (orgx-web-tasks-delete-entry file '(:id "stale-2"))))
         (should (eq (plist-get res :ok) t))
         (should (equal (plist-get res :title) "New item")))))))

(ert-deftest test-orgx-web-tasks-normalize-title-uses-org-keywords ()
  (let ((org-todo-keywords '((sequence "OPEN" "REVIEW" "|" "SHIPPED"))))
    (should (equal "Fix parser"
                   (orgx-web-tasks--normalize-title "** REVIEW [#A] Fix parser :web:")))
    (should (equal "Plain capture"
                   (orgx-web-tasks--normalize-title "Plain capture\nsecond line")))))

(provide 'test-orgx-web-tasks)
;;; test-orgx-web-tasks.el ends here
