;;; test-orgx-web-routes.el --- ERT tests for orgx-web-routes -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests HTTP routes, JSON responses, form capture, undo, and 403 gating
;; on `POST /api/tasks/todo' in `orgx-web-routes'.

;;; Code:

(require 'ert)
(require 'json)
(require 'orgx-web)

(defun test-orgx-web-routes--parse (resp)
  "Decode JSON body of webx-response RESP."
  (json-parse-string (webx-response-body resp)
                     :object-type 'plist
                     :array-type 'array
                     :null-object nil
                     :false-object :false))

(defun test-orgx-web-routes--with-app (fn)
  "Run FN with mounted `orgx-web' routes and temp Org file."
  (let* ((file (make-temp-file "orgx-web-routes-" nil ".org"))
         (orgx-web-shell--controller nil)
         (orgx-web-shell--recent-files nil)
         (orgx-web-task-files (list file))
         (orgx-web-allow-task-mutations nil)
         (orgx-capture-shell-default-file file)
         (orgx-capture-shell-default-headline "Inbox")
         (orgx-capture-shell-target-directory-alist nil)
         (org-capture-templates nil))
    (with-temp-file file (insert "* Inbox\n** TODO Existing task\n"))
    (unwind-protect
        (let* ((shell (orgx-web-shell-create))
               (buf (orgx-web-shell-new-buffer :file file :headline "Inbox"))
               (sid (orgx-web-shell--ensure-session-for-buffer shell buf))
               (routes (orgx-web-routes)))
          (setq orgx-web-shell--controller shell)
          (setf (webx-shell-active-session-id shell) sid)
          (funcall fn routes file sid))
      (dolist (b (orgx-capture-shell--buffers))
        (when-let* ((p (get-buffer-process b))) (delete-process p))
        (kill-buffer b))
      (when-let* ((fb (get-file-buffer file)))
        (with-current-buffer fb (set-buffer-modified-p nil))
        (kill-buffer fb))
      (ignore-errors (delete-file file)))))

(ert-deftest test-orgx-web-routes-index-and-read-apis ()
  (test-orgx-web-routes--with-app
   (lambda (routes file sid)
     (let ((html (webx-dispatch routes
                                (webx-request-create :method 'GET :path "/"
                                                     :prefix "/capture"))))
       (should (= (webx-response-status html) 200))
       (should (string-match-p "ox-shell-form" (webx-response-body html)))
       (should (string-match-p "ox-tasks-tree" (webx-response-body html))))
     (let* ((resp (webx-dispatch routes
                                 (webx-request-create :method 'GET :path "/api/tasks"
                                                      :query `(("session" . ,sid)))))
            (data (test-orgx-web-routes--parse resp)))
       (should (= (webx-response-status resp) 200))
       (should (equal (plist-get data :activeFile) file))
       (should (= (length (plist-get data :files)) 1)))
     (let* ((tpl-resp (webx-dispatch routes
                                     (webx-request-create :method 'GET :path "/api/templates")))
            (tpls (plist-get (test-orgx-web-routes--parse tpl-resp) :templates)))
       (should (= (webx-response-status tpl-resp) 200))
       (should (>= (length tpls) 4)))
     (let* ((hl-resp (webx-dispatch routes
                                    (webx-request-create :method 'GET :path "/api/headlines"
                                                         :query `(("file" . ,file)))))
            (hls (plist-get (test-orgx-web-routes--parse hl-resp) :headlines)))
       (should (seq-some (lambda (h) (equal h "Inbox")) hls))))))

(ert-deftest test-orgx-web-routes-form-and-todo-gating ()
  (test-orgx-web-routes--with-app
   (lambda (routes file sid)
     ;; Form capture
     (let* ((body (json-serialize (list :session sid :title "Form item"
                                        :template "task" :file file
                                        :headline "Inbox" :body "From test")))
            (resp (webx-dispatch routes
                                 (webx-request-create :method 'POST :path "/api/form"
                                                      :body body)))
            (data (test-orgx-web-routes--parse resp)))
       (should (= (webx-response-status resp) 200))
       (should (eq (plist-get data :ok) t))
       ;; Verify Task Explorer sees it marked sessionCaptured
       (let* ((tresp (webx-dispatch routes
                                    (webx-request-create :method 'GET :path "/api/tasks")))
              (tdata (test-orgx-web-routes--parse tresp))
              (inbox (aref (plist-get (aref (plist-get tdata :files) 0) :headings) 0))
              (children (plist-get inbox :children)))
         (should (seq-some (lambda (c)
                             (and (string-match-p "Form item" (plist-get c :title))
                                  (eq (plist-get c :sessionCaptured) t)))
                           children))))
     ;; TODO mutation rejected when disabled
     (let* ((body (json-serialize (list :file file :headlinePath "Inbox/Existing task" :todo "DONE")))
            (resp (webx-dispatch routes
                                 (webx-request-create :method 'POST :path "/api/tasks/todo"
                                                      :body body))))
       (should (= (webx-response-status resp) 403)))
     ;; TODO mutation succeeds when enabled
     (let* ((orgx-web-allow-task-mutations t)
            (body (json-serialize (list :file file :headlinePath "Inbox/Existing task" :todo "DONE")))
            (resp (webx-dispatch routes
                                 (webx-request-create :method 'POST :path "/api/tasks/todo"
                                                      :body body)))
            (data (test-orgx-web-routes--parse resp)))
       (should (= (webx-response-status resp) 200))
       (should (equal (plist-get data :todo) "DONE")))
     ;; Undo capture
     (let* ((uresp (webx-dispatch routes
                                  (webx-request-create :method 'POST :path "/api/shell/undo"
                                                       :body (json-serialize (list :session sid)))))
            (udata (test-orgx-web-routes--parse uresp)))
       (should (= (webx-response-status uresp) 200))
       (should (eq (plist-get udata :ok) t))))))

(provide 'test-orgx-web-routes)
;;; test-orgx-web-routes.el ends here
