;;; test-orgx-web-shell.el --- ERT tests for orgx-web-shell -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests headless `orgx-capture-shell' bridging, slash commands,
;; `title; body' splitting, `;' form trigger events, completions, and undo.

;;; Code:

(require 'ert)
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

(provide 'test-orgx-web-shell)
;;; test-orgx-web-shell.el ends here
