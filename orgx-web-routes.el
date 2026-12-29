;;; orgx-web-routes.el --- HTTP route handlers for orgx-web -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Defines HTTP route handlers mounted under `orgx-web-prefix' via
;; `webx-apps-register'.

;;; Code:

(require 'logx)
(require 'webx)
(require 'orgx-web-shell)
(require 'orgx-web-tasks)
(require 'orgx-web-ui)

(defvar orgx-web-allow-task-mutations)

(defun orgx-web-routes--parse-json (request)
  "Parse JSON body of REQUEST, returning nil on empty body."
  (condition-case err
      (webx-request-json request 'array)
    (json-error
     (user-error "Invalid JSON body: %s" (error-message-string err)))))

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
                    (list explicit-file)
                  (orgx-web-shell-active-files session include-agenda))))
    (webx-json
     (orgx-web-tasks-snapshot files
                              :active-file (plist-get ctx :file)
                              :active-headline (plist-get ctx :headline)))))

(defun orgx-web-routes-templates (_request)
  "Return available capture templates as JSON."
  (webx-json (list :templates (orgx-web-shell-templates))))

(defun orgx-web-routes-headlines (request)
  "Return outline heading paths for REQUEST query param `file' as JSON."
  (let* ((file (or (webx-request-query-param request "file")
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

(defun orgx-web-routes-form (request)
  "Commit a structured capture form POST in REQUEST."
  (condition-case err
      (let* ((payload (orgx-web-routes--parse-json request))
             (session (plist-get payload :session))
             (result (orgx-web-shell-commit-form payload session)))
        (webx-json result))
    (user-error
     (webx-error 400 (error-message-string err)))))

(defun orgx-web-routes-undo (request)
  "Undo the most recent capture for REQUEST's session."
  (condition-case err
      (let* ((payload (orgx-web-routes--parse-json request))
             (session (or (plist-get payload :session)
                          (webx-request-query-param request "session")))
             (result (orgx-web-shell-undo session)))
        (webx-json result))
    (user-error
     (webx-error 400 (error-message-string err)))))

(defun orgx-web-routes-task-todo (request)
  "Toggle or set a heading's TODO state for REQUEST when mutations are enabled."
  (if (not orgx-web-allow-task-mutations)
      (progn
        (logx-warn :cat 'orgx-web :msg "Rejected task mutation (disabled)")
        (webx-error 403 "Task mutations are disabled (set orgx-web-allow-task-mutations)"))
    (condition-case err
        (let* ((payload (orgx-web-routes--parse-json request))
               (file (plist-get payload :file))
               (state (plist-get payload :todo)))
          (unless (and (stringp file) (not (string-empty-p file)))
            (user-error "Missing target file"))
          (webx-json (orgx-web-tasks-set-todo file payload state)))
      (user-error
       (webx-error 400 (error-message-string err))))))

(defun orgx-web-routes ()
  "Return the list of `webx-route' objects for Orgx Capture Web."
  (list
   (webx-route 'GET "/" #'orgx-web-routes-index 'index)
   (webx-route 'GET "/api/tasks" #'orgx-web-routes-tasks 'tasks)
   (webx-route 'GET "/api/templates" #'orgx-web-routes-templates 'templates)
   (webx-route 'GET "/api/headlines" #'orgx-web-routes-headlines 'headlines)
   (webx-route 'GET "/api/sessions" #'orgx-web-routes-sessions 'sessions)
   (webx-route 'GET "/api/recent" #'orgx-web-routes-recent 'recent)
   (webx-route 'POST "/api/form" #'orgx-web-routes-form 'form)
   (webx-route 'POST "/api/shell/undo" #'orgx-web-routes-undo 'undo)
   (webx-route 'POST "/api/tasks/todo" #'orgx-web-routes-task-todo 'task-todo)))

(provide 'orgx-web-routes)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-routes.el ends here
