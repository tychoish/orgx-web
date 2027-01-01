;;; orgx-web-routes.el --- HTTP route handlers for orgx-web -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Defines HTTP route handlers mounted under `orgx-web-prefix' via
;; `webx-apps-register'.

;;; Code:

(require 'orgx-web-manifest)
(require 'logx)
(require 'webx)
(require 'orgx-web-shell)
(require 'orgx-web-tasks)
(require 'orgx-web-ui)

(defvar orgx-web-allow-task-mutations)

(defun orgx-web-routes--parse-json (request)
  "Parse JSON body of REQUEST, requiring nil or a JSON object plist."
  (let ((val (webx-request-json request 'array)))
    (unless (or (null val)
                (and (listp val) (plistp val) (keywordp (car val))))
      (user-error "Expected JSON object"))
    val))

(defun orgx-web-routes-index (request)
  "Render the main Orgx Capture Web HTML page for REQUEST."
  (let ((ctx (orgx-web-shell-active-context
              (webx-request-query-param request "session"))))
    (webx-html (orgx-web-ui-page (webx-request-prefix request) ctx))))

(defun orgx-web-routes-tasks (request)
  "Return mtime-cached Org task tree JSON for REQUEST."
  (let* ((session (webx-request-query-param request "session"))
         (include-agenda (equal (webx-request-query-param request "agenda") "1"))
         (explicit-file (webx-request-query-param request "file"))
         (ctx (orgx-web-shell-active-context session))
         (files (if (and explicit-file (not (string-empty-p explicit-file)))
                    (list (orgx-web-shell-validate-org-path explicit-file))
                  (orgx-web-shell-active-files session include-agenda)))
         (snap (orgx-web-tasks-snapshot files
                                        :active-file (plist-get ctx :file)
                                        :active-headline (plist-get ctx :headline))))
    (webx-json (plist-put snap :denotePrefix (orgx-web-ui-denote-prefix)))))

(defun orgx-web-routes-templates (_request)
  "Return available capture templates as JSON."
  (webx-json (list :templates (orgx-web-shell-templates))))

(defun orgx-web-routes-headlines (request)
  "Return outline heading paths for REQUEST query param `file' as JSON."
  (let* ((explicit-file (webx-request-query-param request "file"))
         (file (if (and explicit-file (not (string-empty-p explicit-file)))
                   (orgx-web-shell-validate-org-path explicit-file)
                 (plist-get (orgx-web-shell-active-context
                             (webx-request-query-param request "session"))
                            :file))))
    (webx-json
     (list :file (or file "")
           :headlines (orgx-web-shell-headlines file)))))

(defun orgx-web-routes-sessions (_request)
  "Return live capture shell sessions as JSON."
  (webx-json
   (list :active (webx-shell-active-session-id (orgx-web-shell-ensure-controller))
         :sessions (orgx-web-shell-sessions))))

(defun orgx-web-routes-recent (request)
  "Return recent captures for REQUEST's session as JSON."
  (let ((session (webx-request-query-param request "session")))
    (webx-json (list :items (orgx-web-shell-recent session)))))

(defun orgx-web-routes-recent-delete (request)
  "Delete a recent capture entry identified by `:index' in REQUEST."
  (let* ((raw-index (webx-request-param request "index"))
         (index (if (and raw-index (string-match-p "\\`[0-9]+\\'" raw-index))
                    (string-to-number raw-index)
                  (user-error "Invalid recent entry index: %s" (or raw-index ""))))
         (session (webx-request-query-param request "session"))
         (raw-file (webx-request-query-param request "file"))
         (file (when (and raw-file (not (string-empty-p raw-file)))
                 (orgx-web-shell-validate-org-path raw-file)))
         (raw-pos (webx-request-query-param request "pos"))
         (pos (when (and raw-pos (string-match-p "\\`[0-9]+\\'" raw-pos))
                (string-to-number raw-pos))))
    (webx-json
     (orgx-web-shell-delete-recent index :session-id session :file file :pos pos))))

(defun orgx-web-routes-form (request)
  "Commit a structured capture form POST in REQUEST."
  (let* ((payload (orgx-web-routes--parse-json request))
         (session (plist-get payload :session))
         (result (orgx-web-shell-commit-form payload session)))
    (webx-json result)))

(defun orgx-web-routes-undo (request)
  "Undo the most recent capture for REQUEST's session."
  (let* ((payload (orgx-web-routes--parse-json request))
         (session (or (plist-get payload :session)
                      (webx-request-query-param request "session")))
         (result (orgx-web-shell-undo session)))
    (webx-json result)))

(defun orgx-web-routes-task-todo (request)
  "Toggle or set a heading's TODO state for REQUEST when mutations are enabled."
  (if (not orgx-web-allow-task-mutations)
      (progn
        (logx-warn :cat 'orgx-web :msg "Rejected task mutation (disabled)")
        (webx-error 403 "Task mutations are disabled (set orgx-web-allow-task-mutations)"))
    (let* ((payload (orgx-web-routes--parse-json request))
           (file (orgx-web-shell-validate-org-path (plist-get payload :file)))
           (state (plist-get payload :todo)))
      (webx-json (orgx-web-tasks-set-todo file payload state)))))

(defun orgx-web-routes ()
  "Return the list of `webx-route' objects for Orgx Capture Web."
  (append
   (orgx-web-manifest-routes "Capture")
   (list
   (webx-route 'GET "/" #'orgx-web-routes-index 'index)
   (webx-route 'GET "/api/tasks" #'orgx-web-routes-tasks 'tasks)
   (webx-route 'GET "/api/templates" #'orgx-web-routes-templates 'templates)
   (webx-route 'GET "/api/headlines" #'orgx-web-routes-headlines 'headlines)
   (webx-route 'GET "/api/sessions" #'orgx-web-routes-sessions 'sessions)
   (webx-route 'GET "/api/recent" #'orgx-web-routes-recent 'recent)
   (webx-route 'DELETE "/api/recent/:index" #'orgx-web-routes-recent-delete 'recent-delete)
   (webx-route 'POST "/api/form" #'orgx-web-routes-form 'form)
   (webx-route 'POST "/api/shell/undo" #'orgx-web-routes-undo 'undo)
   (webx-route 'POST "/api/tasks/todo" #'orgx-web-routes-task-todo 'task-todo))))

(provide 'orgx-web-routes)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-routes.el ends here
