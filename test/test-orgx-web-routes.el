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
       (should (string-search "id=\"ox-shell-form\" class=\"ox-composer\" autocomplete=\"off\""
                              (webx-response-body html)))
       (should (string-search "id=\"ox-shell-input\" type=\"search\""
                              (webx-response-body html)))
       (should (string-search "interactive-widget=resizes-content" (webx-response-body html)))
       (should (string-match-p "ox-tasks-tree" (webx-response-body html)))
       (should (string-match-p "ox-commands-menu" (webx-response-body html)))
       (should (string-match-p "ox-display" (webx-response-body html)))
       (should (string-search "Source+Serif+4" (webx-response-body html)))
       (should (string-search ">c.</span>" (webx-response-body html)))
       (should (string-search "data-ox-denote-prefix=" (webx-response-body html)))
       (should (string-search "data-ox-agenda-prefix=" (webx-response-body html)))
       (should (string-search "role=\"tablist\"" (webx-response-body html)))
       (should (string-search "id=\"ox-task-filters\"" (webx-response-body html)))
       (should (string-search "ox-commander" (webx-response-body html)))
       (should (string-search "ox-commander-preview" (webx-response-body html)))
       (should-not (string-search "id=\"ox-task-refresh\"" (webx-response-body html)))
       (should (string-search "enterkeyhint=\"search\"" (webx-response-body html)))
       (should (string-match-p
                "id=\"ox-hide-done\" type=\"button\" class=\"webx-chip\""
                (webx-response-body html)))
       (should (string-search "<dialog id=\"ox-form-dialog\"" (webx-response-body html)))
       (should (string-search "id=\"ox-form-close\"" (webx-response-body html)))
       (should-not (string-search "data-webx-panel=\"form\"" (webx-response-body html)))
       (should (seq-every-p (lambda (cmd)
                              (string-search (format "data-value=\"%s\"" cmd)
                                             (webx-response-body html)))
                            '("/target " "/template " "/form" "/undo" "/recent" "/new" "/clear" "/help")))
       (let ((css (webx-css-render (orgx-web-ui-styles))))
         (should (string-match-p "\\.ox-ws-badge{[^}]*border-radius:var(--radius-control, 6px)" css))
         (should (string-match-p "\\.ox-form-dialog{[^}]*border-radius:10px" css))
         (should (string-search ".webx-main--full-bleed{padding:0;min-height:0;overflow:hidden;}" css))
         (should (string-search ".ox-form-dialog::backdrop" css))
         (should (string-match-p "#ox-app \\.ox-tasks-filters \\.webx-chip{[^}]*min-height:36px" css))
         (should (string-search ".ox-file-group[data-open=false] > .ox-file-header" css)))
       (should-not (string-match-p "ox-chip-bar" (webx-response-body html))))
     (let* ((resp (webx-dispatch routes
                                 (webx-request-create :method 'GET :path "/api/tasks"
                                                      :query `(("session" . ,sid)))))
            (data (test-orgx-web-routes--parse resp)))
       (should (= (webx-response-status resp) 200))
       (should (equal (plist-get data :activeFile) file))
       (should (plist-member data :denotePrefix))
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

(ert-deftest test-orgx-web-routes-recent-delete-and-styles ()
  (test-orgx-web-routes--with-app
   (lambda (routes file sid)
     (let ((css (webx-css-render (orgx-web-ui-styles)))
           (html (webx-response-body
                  (webx-dispatch routes
                                 (webx-request-create :method 'GET :path "/"
                                                      :prefix "/capture")))))
       (should (string-search "id=\"ox-recent-panel\"" html))
       (should (string-match-p "\\.ox-tasks-search-row input{[^}]*min-height:36px" css)))
     (let ((cresp (webx-dispatch
                   routes
                   (webx-request-create
                    :method 'POST :path "/api/form"
                    :body (json-serialize (list :session sid :title "Delete me"
                                                :template "task" :file file
                                                :headline "Inbox"))))))
       (should (= (webx-response-status cresp) 200)))
     (let* ((rresp (webx-dispatch routes
                                  (webx-request-create :method 'GET :path "/api/recent"
                                                       :query `(("session" . ,sid)))))
            (items (plist-get (test-orgx-web-routes--parse rresp) :items)))
       (should (= (length items) 1))
       (should (= (plist-get (aref items 0) :index) 0)))
     (should (= (webx-response-status
                 (webx-dispatch routes
                                (webx-request-create :method 'DELETE :path "/api/recent/bad"
                                                     :query `(("session" . ,sid)))))
                400))
     (let* ((dresp (webx-dispatch routes
                                  (webx-request-create :method 'DELETE :path "/api/recent/0"
                                                       :query `(("session" . ,sid)
                                                                ("file" . ,file)))))
            (ddata (test-orgx-web-routes--parse dresp)))
       (should (= (webx-response-status dresp) 200))
       (should (eq (plist-get ddata :ok) t))
       (should (eq (plist-get ddata :deletedFromFile) t))
       (let ((contents (with-temp-buffer (insert-file-contents file) (buffer-string))))
         (should-not (string-search "Delete me" contents)))))))

(ert-deftest test-orgx-web-routes-rejects-non-object-json ()
  (test-orgx-web-routes--with-app
   (lambda (routes _file _sid)
     (dolist (bad '("[]" "\"hello\"" "42"))
       (let ((resp (webx-dispatch routes
                                  (webx-request-create :method 'POST :path "/api/form"
                                                       :body bad))))
         (should (= (webx-response-status resp) 400)))))))

(ert-deftest test-orgx-web-routes-validates-org-paths ()
  (test-orgx-web-routes--with-app
   (lambda (routes _file sid)
     (let* ((org-directory (make-temp-file "orgx-web-root-" t))
            (denote-directory nil)
            (outside-org (make-temp-file "orgx-web-outside-" nil ".org"))
            (non-org (make-temp-file "orgx-web-notorg-" nil ".txt"))
            (orgx-web-allow-task-mutations t))
       (unwind-protect
           (progn
             (with-temp-file outside-org (insert "* Outside\n"))
             (with-temp-file non-org (insert "not org\n"))
             ;; Non-.org path rejected
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'GET :path "/api/tasks"
                                         :query `(("file" . ,non-org)))))
                        400))
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'GET :path "/api/headlines"
                                         :query `(("file" . ,non-org)))))
                        400))
             ;; Out-of-root .org path rejected across routes
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'GET :path "/api/tasks"
                                         :query `(("file" . ,outside-org)))))
                        400))
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'GET :path "/api/headlines"
                                         :query `(("file" . ,outside-org)))))
                        400))
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'POST :path "/api/form"
                                         :body (json-serialize
                                                (list :session sid
                                                      :title "Escape"
                                                      :file outside-org)))))
                        400))
             (should (= (webx-response-status
                         (webx-dispatch routes
                                        (webx-request-create
                                         :method 'POST :path "/api/tasks/todo"
                                         :body (json-serialize
                                                (list :file outside-org
                                                      :headlinePath "Outside"
                                                      :todo "DONE")))))
                        400)))
         (ignore-errors (delete-file outside-org))
         (ignore-errors (delete-file non-org))
         (ignore-errors (delete-directory org-directory t)))))))

(ert-deftest test-orgx-web-routes-ws-handler-refreshes-hub ()
  (let ((orig-hub orgx-web-tasks--hub)
        (hub-a (webx-ws-hub-create))
        (hub-b (webx-ws-hub-create)))
    (unwind-protect
        (progn
          (orgx-web-tasks-set-hub hub-a)
          (cl-letf (((symbol-function 'orgx-web-shell-handle-ws)
                     (lambda (&rest _) nil)))
            (orgx-web--ws-handler 'client "{}" hub-b))
          (should (eq orgx-web-tasks--hub hub-b)))
      (orgx-web-tasks-set-hub orig-hub))))

(provide 'test-orgx-web-routes)
;;; test-orgx-web-routes.el ends here
