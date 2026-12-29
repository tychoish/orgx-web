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

(provide 'test-orgx-web-tasks)
;;; test-orgx-web-tasks.el ends here
