;;; test-orgx-web-shell.el --- ERT tests for orgx-web-shell -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests headless `orgx-capture-shell' bridging, slash commands,
;; `title; body' splitting, `;' form trigger events, completions, and undo.

;;; Code:

(require 'ert)
(require 'org-capture)
(require 'orgx-web-shell)

(defun test-orgx-web-shell--with-env (fn)
  "Run FN with a temp Org target file and isolated shell controller."
  (let* ((file (make-temp-file "orgx-web-shell-" nil ".org"))
         (orgx-web-shell--controller nil)
         (orgx-web-shell--recent-files nil)
         (orgx-web-shell--attached-hub nil)
         (orgx-capture-shell-default-file file)
         (orgx-capture-shell-default-headline "Tasks")
         (orgx-capture-shell-target-directory-alist nil)
         (org-capture-templates nil)
         (captured-events nil))
    (with-temp-file file (insert "* Tasks\n"))
    (unwind-protect
        (let* ((hub (webx-ws-hub-create))
               (shell (orgx-web-shell-create hub))
               (buf (orgx-web-shell-new-buffer :file file :headline "Tasks"))
               (sid (orgx-web-shell--ensure-session-for-buffer shell buf))
               (session (webx-shell-get-session shell sid)))
          (setq orgx-web-shell--controller shell)
          (setf (webx-shell-active-session-id shell) sid)
          (cl-letf (((symbol-function 'webx-ws-broadcast)
                     (lambda (_hub _topic payload)
                       (push payload captured-events))))
            (funcall fn shell session sid file (lambda () (nreverse captured-events)))))
      (dolist (b (orgx-capture-shell--buffers))
        (when-let* ((p (get-buffer-process b))) (delete-process p))
        (kill-buffer b))
      (when-let* ((fb (get-file-buffer file)))
        (with-current-buffer fb (set-buffer-modified-p nil))
        (kill-buffer fb))
      (ignore-errors (delete-file file)))))

(ert-deftest test-orgx-web-shell-capture-and-undo ()
  (test-orgx-web-shell--with-env
   (lambda (shell session sid file _events)
     (let ((out (orgx-web-shell--on-submit session "Buy coffee; beans from roaster" shell)))
       (should (string-match-p "Captured ->" out))
       (let ((contents (with-temp-buffer (insert-file-contents file) (buffer-string))))
         (should (string-match-p "Buy coffee" contents))
         (should (string-match-p "beans from roaster" contents)))
       (should (= (length (orgx-web-shell-recent sid)) 1))
       (let ((undo-res (orgx-web-shell-undo sid)))
         (should (eq (plist-get undo-res :ok) t))
         (should (= (length (orgx-web-shell-recent sid)) 0)))))))

(ert-deftest test-orgx-web-shell-delete-recent-specific-and-stale ()
  (test-orgx-web-shell--with-env
   (lambda (shell session sid file _events)
     (orgx-web-shell--on-submit session "First recent" shell)
     (orgx-web-shell--on-submit session "Second recent" shell)
     (let ((recent (orgx-web-shell-recent sid)))
       (should (= (length recent) 2))
       (should (= (plist-get (aref recent 0) :index) 0))
       (should (= (plist-get (aref recent 1) :index) 1))
       ;; Delete the older entry (index 1), preserving index 0.
       (let ((res (orgx-web-shell-delete-recent
                   1 :session-id sid :file file :pos (plist-get (aref recent 1) :pos))))
         (should (eq (plist-get res :ok) t))
         (should (eq (plist-get res :deletedFromFile) t)))
       (let ((contents (with-temp-buffer (insert-file-contents file) (buffer-string))))
         (should (string-search "Second recent" contents))
         (should-not (string-search "First recent" contents)))
       (should (= (length (orgx-web-shell-recent sid)) 1))
       ;; Reject out-of-range index and mismatched file/pos.
       (should-error (orgx-web-shell-delete-recent 5 :session-id sid) :type 'user-error)
       (should-error (orgx-web-shell-delete-recent 0 :session-id sid :pos 99999) :type 'user-error)
       ;; Manually removing text from disk still clears the stale ring entry.
       (with-temp-file file (insert "* Tasks\n"))
       (let ((stale-res (orgx-web-shell-delete-recent 0 :session-id sid)))
         (should (eq (plist-get stale-res :ok) t))
         (should (eq (plist-get stale-res :deletedFromFile) :false))
         (should (= (length (orgx-web-shell-recent sid)) 0)))))))

(ert-deftest test-orgx-web-shell-semicolon-opens-form ()
  (test-orgx-web-shell--with-env
   (lambda (shell session _sid _file events)
     (let ((out (orgx-web-shell--on-submit session "Plan retreat;" shell)))
       (should (string-match-p "form" (downcase out)))
       (let ((ev (seq-find (lambda (e) (equal (plist-get e :type) "form:open"))
                           (funcall events))))
         (should ev)
         (should (equal (plist-get ev :title) "Plan retreat")))))))

(ert-deftest test-orgx-web-shell-slash-commands-and-completions ()
  (test-orgx-web-shell--with-env
   (lambda (shell session _sid file _events)
     (should (string-match-p "Available slash commands"
                             (orgx-web-shell--on-submit session "/help" shell)))
     (should (string-match-p "note"
                             (orgx-web-shell--on-submit session "/template note" shell)))
     (let ((new-out (orgx-web-shell--on-submit session (concat "/new " file ":Tasks") shell)))
       (should (string-match-p "Opened new capture shell" new-out)))
     (let ((cmds (orgx-web-shell--on-complete session "/t" shell)))
       (should (member "/target" cmds))
       (should (member "/template" cmds)))
     (let ((hls (orgx-web-shell--on-complete session (concat "/target " file ":") shell)))
       (should (seq-some (lambda (h) (string-suffix-p ":Tasks" h)) hls))))))

(ert-deftest test-orgx-web-shell-clear-and-empty-return-nil ()
  (test-orgx-web-shell--with-env
   (lambda (shell session _sid _file _events)
     (should (null (orgx-web-shell--on-submit session "" shell)))
     (should (null (orgx-web-shell--on-submit session "   " shell)))
     (should (null (orgx-web-shell--on-submit session "/clear" shell))))))

(ert-deftest test-orgx-web-shell-empty-session-id-uses-active ()
  (test-orgx-web-shell--with-env
   (lambda (_shell _session sid _file _events)
     (let ((ctx (orgx-web-shell-active-context "")))
       (should (equal (plist-get ctx :session) sid))))))

(ert-deftest test-orgx-web-shell-new-updates-active-session ()
  (test-orgx-web-shell--with-env
   (lambda (shell session sid file _events)
     (orgx-web-shell--on-submit session (concat "/new " file ":Tasks") shell)
     (let ((active (webx-shell-active-session-id shell)))
       (should active)
       (should-not (equal active sid))))))

(ert-deftest test-orgx-web-shell-interactive-template-check ()
  (test-orgx-web-shell--with-env
   (lambda (shell session _sid file events)
     (let ((org-capture-templates
            `(("q" "Quick" entry (file+headline ,file "Tasks") "* TODO %?\n")
              ("p" "Prompt" entry (file+headline ,file "Tasks") "* TODO %^{Title}\n"))))
       (orgx-web-shell--on-submit session "/template q" shell)
       (let ((out (orgx-web-shell--on-submit session "Quick cursor task" shell)))
         (should (string-match-p "Captured ->" out))
         (should-not (seq-some (lambda (e) (equal (plist-get e :type) "form:open"))
                               (funcall events))))
       (orgx-web-shell--on-submit session "/template p" shell)
       (let ((out (orgx-web-shell--on-submit session "Needs prompt" shell)))
         (should (string-match-p "form" (downcase out)))
         (should (seq-some (lambda (e) (equal (plist-get e :type) "form:open"))
                           (funcall events))))))))

(ert-deftest test-orgx-web-shell-custom-form-trigger-unescapes ()
  (test-orgx-web-shell--with-env
   (lambda (shell session sid file _events)
     (let ((buf (plist-get (orgx-web-shell-active-context sid) :buffer)))
       (with-current-buffer buf
         (setq-local orgx-capture-shell-form-trigger "!"))
       (orgx-web-shell--on-submit session "Bang test!!" shell)
       (let ((contents (with-temp-buffer (insert-file-contents file) (buffer-string))))
         (should (string-match-p "Bang test!" contents))
         (should-not (string-match-p "Bang test!!" contents)))))))

(ert-deftest test-orgx-web-shell-relative-target-completion ()
  (test-orgx-web-shell--with-env
   (lambda (shell session sid file _events)
     (let* ((dir (file-name-directory file))
            (name (file-name-nondirectory file))
            (buf (plist-get (orgx-web-shell-active-context sid) :buffer)))
       (with-current-buffer buf
         (setq-local default-directory dir))
       (let ((hls (orgx-web-shell--on-complete session (concat "/target " name ":") shell)))
         (should (seq-some (lambda (h) (string-suffix-p ":Tasks" h)) hls)))))))

(ert-deftest test-orgx-web-shell-commit-form-nil-file-resolves-target ()
  (test-orgx-web-shell--with-env
   (lambda (_shell _session sid file _events)
     (let ((buf (plist-get (orgx-web-shell-active-context sid) :buffer)))
       (with-current-buffer buf
         (setq orgx-capture-shell-current-file nil))
       (let ((res (orgx-web-shell-commit-form
                   '(:title "Resolved target item" :file nil :body "Details")
                   sid)))
         (should (eq (plist-get res :ok) t))
         (should (equal (plist-get res :file) (expand-file-name file)))
         (should (member (expand-file-name file) orgx-web-shell--recent-files))
         (let ((contents (with-temp-buffer (insert-file-contents file) (buffer-string))))
           (should (string-match-p "Resolved target item" contents))))))))

(provide 'test-orgx-web-shell)
;;; test-orgx-web-shell.el ends here
