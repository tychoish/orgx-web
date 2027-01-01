;;; orgx-web-agenda-routes.el --- Read-only HTTP and JSON routes for orgx-agenda -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Exposes read-only SSR HTML and JSON resource routes for the Org-Agenda
;; web application.  Write methods return 405 with an `Allow' header via
;; `webx-resource-routes'.

;;; Code:

(require 'orgx-web-manifest)
(require 'orgx-web-agenda-model)
(require 'orgx-web-agenda-ui)
(require 'orgx-web-tasks)
(require 'json)
(require 'url-util)
(require 'webx)
(require 'webx-resource)

(defvar orgx-web-allow-task-mutations)

(defconst orgx-web-agenda-routes--last-view-cookie
  "orgx-agenda-last-view"
  "Cookie storing the user's most recently visited agenda view key.")

(defun orgx-web-agenda-routes--cookie-value (request name)
  "Return cookie NAME from REQUEST's Cookie header, or nil."
  (when-let* ((header (and request (webx-request-header request "Cookie")))
              (parts (split-string header ";" t "[ \t]+")))
    (seq-some (lambda (part)
                (when-let* ((pos (string-search "=" part))
                            ((string= (substring part 0 pos) name)))
                  (url-unhex-string (substring part (1+ pos)))))
              parts)))

(defun orgx-web-agenda-routes--set-last-view-cookie (resp prefix view-key)
  "Attach `Set-Cookie' for VIEW-KEY to RESP under mount PREFIX."
  (when (and resp (stringp view-key) (not (string-empty-p view-key)))
    (let* ((base (string-remove-suffix "/" (or prefix "/agenda")))
           (cookie (format "%s=%s; Path=%s/; Max-Age=2592000; SameSite=Lax"
                           orgx-web-agenda-routes--last-view-cookie
                           (url-hexify-string view-key)
                           base))
           (headers (webx-response-headers resp)))
      (setf (webx-response-headers resp)
            (cons (cons "Set-Cookie" cookie) headers))))
  resp)

(defun orgx-web-agenda-routes--resolve-default-view (request catalog)
  "Choose default view key from REQUEST cookie or CATALOG default."
  (let* ((cookie-key (orgx-web-agenda-routes--cookie-value
                      request orgx-web-agenda-routes--last-view-cookie))
         (views (append (plist-get catalog :views) nil)))
    (if (and cookie-key
             (seq-some (lambda (v) (equal (plist-get v :key) cookie-key)) views))
        cookie-key
      (plist-get catalog :defaultView))))

(defun orgx-web-agenda-routes--html-view (request key)
  "Render SSR HTML agenda view KEY for REQUEST."
  (condition-case err
      (let* ((catalog (orgx-web-agenda-views-payload))
             (view-key (if (and key (not (string-empty-p key)))
                           key
                         (orgx-web-agenda-routes--resolve-default-view request catalog)))
             (span (webx-request-query-param request "span"))
             (date (webx-request-query-param request "date"))
             (query (webx-request-query-param request "q"))
             (sync-p (equal (webx-request-query-param request "sync") "1"))
             (cached (unless sync-p
                       (orgx-web-agenda-cached-view
                        view-key :span span :date date :query query)))
             (defer-p (and (not cached)
                           (not sync-p)
                           (eq (orgx-web-agenda-async-strategy) 'subprocess)))
             (snapshot
              (cond
               (cached cached)
               (defer-p
                (let ((view (orgx-web-agenda-find-view view-key)))
                  (unless view
                    (signal 'orgx-web-agenda-not-found (list view-key)))
                  (list :view view
                        :span (orgx-web-agenda--validate-span span)
                        :startDate (orgx-web-agenda--validate-date date)
                        :query (string-trim (or query ""))
                        :totalCount 0
                        :sections []
                        :pending t
                        :allowMutations (if (bound-and-true-p orgx-web-allow-task-mutations) t :false)
                        :denotePrefix (orgx-web-paths-app-prefix 'denote)
                        :capturePrefix (orgx-web-paths-app-prefix 'orgx-web)
                        :warnings [])))
               (t (orgx-web-agenda-render-view
                   view-key :span span :date date :query query))))
             (snapshot (plist-put (copy-sequence snapshot)
                                  :allowMutations
                                  (if (bound-and-true-p orgx-web-allow-task-mutations)
                                      t :false)))
             (resp (webx-html (orgx-web-agenda-ui-page
                               (webx-request-prefix request) catalog snapshot))))
        (orgx-web-agenda-routes--set-last-view-cookie
         resp (webx-request-prefix request) view-key))
    (orgx-web-agenda-not-found
     (webx-response-create :status 404
                           :headers '(("Content-Type" . "text/html; charset=utf-8"))
                           :body (webx-dom-render
                                  (webx-dom-page
                                   :title "Agenda view not found"
                                   :body (webx-empty-state
                                          :title "View not found"
                                          :message (format "Unknown agenda view: %s"
                                                           (or (cadr err) ""))
                                          :action `(a ((href . ,(concat (string-remove-suffix
                                                                         "/" (or (webx-request-prefix request)
                                                                                 "/agenda"))
                                                                        "/")))
                                                      "Back to agenda"))))))
    (user-error
     (webx-error 400 (error-message-string err)))))

(defun orgx-web-agenda-routes-index (request)
  "Render the default or queried SSR HTML agenda page for REQUEST."
  (orgx-web-agenda-routes--html-view
   request (webx-request-query-param request "view")))

(defun orgx-web-agenda-routes-view-html (request)
  "Render SSR HTML agenda page for path param `:key' in REQUEST."
  (orgx-web-agenda-routes--html-view
   request (webx-request-param request "key")))

(defun orgx-web-agenda-routes-api-views (_request)
  "Return the agenda view catalog JSON payload."
  (plist-put (copy-sequence (orgx-web-agenda-views-payload))
             :allowMutations
             (if (bound-and-true-p orgx-web-allow-task-mutations) t :false)))

(defun orgx-web-agenda-routes--job-response (result prefix key)
  "Convert async job RESULT plist into a `webx-response'."
  (cond
   ((eq (plist-get result :status) 'ok)
    (orgx-web-agenda-routes--set-last-view-cookie
     (webx-json (plist-get result :snapshot)) prefix key))
   ((plist-get result :not-found)
    (webx-error 404 (or (plist-get result :error) "Unknown agenda view")))
   ((plist-get result :bad-request)
    (webx-error 400 (or (plist-get result :error) "Bad request")))
   ((plist-get result :cancelled)
    (webx-response-create
     :status 408
     :headers '(("Content-Type" . "application/json; charset=utf-8"))
     :body (json-encode
            (list :error (or (plist-get result :error) "Agenda load cancelled.")
                  :cancelled t))))
   (t
    (webx-error 500 (or (plist-get result :error) "Agenda load failed.")))))

(defun orgx-web-agenda-routes-api-view (request)
  "Return rendered agenda snapshot JSON for resource `:id' in REQUEST."
  (let ((key (webx-request-param request "id"))
        (span (webx-request-query-param request "span"))
        (date (webx-request-query-param request "date"))
        (query (webx-request-query-param request "q"))
        (job-id (webx-request-query-param request "jobId"))
        (prefix (webx-request-prefix request)))
    (if (and (or (plist-get (webx-request-state request) :webx-respond)
                 (and (boundp 'webx-respond-function) webx-respond-function))
             (not (eq (orgx-web-agenda-async-strategy) 'sync)))
        (progn
          (orgx-web-agenda-render-view-async
           key
           (lambda (result)
             (webx-respond
              request
              (orgx-web-agenda-routes--job-response result prefix key)))
           :span span :date date :query query :job-id job-id)
          :async)
      (condition-case err
          (orgx-web-agenda-routes--set-last-view-cookie
           (webx-json
            (orgx-web-agenda-render-view key :span span :date date :query query))
           prefix key)
        (orgx-web-agenda-not-found
         (webx-error 404 (format "Unknown agenda view: %s" (or (cadr err) ""))))
        (user-error
         (webx-error 400 (error-message-string err)))
        (quit
         (orgx-web-agenda-routes--job-response
          '(:status error :cancelled t :error "Agenda load cancelled in Emacs.")
          prefix key))))))

(defun orgx-web-agenda-routes-api-cancel-job (request)
  "Cancel an in-flight background agenda job identified by `:id'."
  (let* ((job-id (webx-request-param request "id"))
         (cancelled (orgx-web-agenda-cancel-job
                     job-id "Agenda load cancelled by user.")))
    (webx-json (list :jobId job-id
                     :cancelled (if cancelled t :false)))))

(defun orgx-web-agenda-routes-api-entry (request)
  "Return heading body and drawers detail JSON for `:id' and `?file='."
  (condition-case err
      (let* ((id (webx-request-param request "id"))
             (file (webx-request-query-param request "file"))
             (pos-str (webx-request-query-param request "pos"))
             (pos (when (and pos-str (string-match-p "\\`[0-9]+\\'" pos-str))
                    (string-to-number pos-str))))
        (webx-json
         (orgx-web-agenda-entry-detail file (list :id id :pos pos))))
    (orgx-web-agenda-not-found
     (webx-error 404 (format "Entry not found: %s" (or (cadr err) ""))))
    (user-error
     (webx-error 400 (error-message-string err)))))

(defun orgx-web-agenda-routes-api-delete-entry (request)
  "Delete Org heading `:id' in `?file=' when task mutations are enabled."
  (if (not (bound-and-true-p orgx-web-allow-task-mutations))
      (progn
        (logx-warn :cat 'orgx-web-agenda :msg "Rejected entry deletion (disabled)")
        (webx-error 403 "Task mutations are disabled (set orgx-web-allow-task-mutations)"))
    (condition-case err
        (let* ((id (webx-request-param request "id"))
               (file (webx-request-query-param request "file"))
               (hl-path (webx-request-query-param request "headlinePath"))
               (pos-str (webx-request-query-param request "pos"))
               (pos (when (and pos-str (string-match-p "\\`[0-9]+\\'" pos-str))
                      (string-to-number pos-str)))
               (safe-file (orgx-web-paths-validate-org-path file))
               (result (orgx-web-tasks-delete-entry
                        safe-file
                        (list :id id :pos pos :headlinePath hl-path))))
          (webx-json (plist-put result :id id)))
      (orgx-web-tasks-not-found
       (webx-error 404 (or (cadr err) "Entry not found")))
      (user-error
       (webx-error 400 (error-message-string err))))))

(defun orgx-web-agenda-routes ()
  "Return the list of `webx-route' objects for Orgx Agenda Web."
  (append
   (orgx-web-manifest-routes "Agenda")
   (list
    (webx-route 'GET "/" #'orgx-web-agenda-routes-index 'agenda-index)
    (webx-route 'GET "/v/:key" #'orgx-web-agenda-routes-view-html 'agenda-view)
    (webx-route 'POST "/api/jobs/:id/cancel" #'orgx-web-agenda-routes-api-cancel-job 'agenda-job-cancel)
    (webx-route 'GET "/api/entries/:id" #'orgx-web-agenda-routes-api-entry 'agenda-entry)
    (webx-route 'DELETE "/api/entries/:id" #'orgx-web-agenda-routes-api-delete-entry 'agenda-entry-delete))
   (webx-resource-routes
    "/api/views"
    :list #'orgx-web-agenda-routes-api-views
    :get #'orgx-web-agenda-routes-api-view)))

(provide 'orgx-web-agenda-routes)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda-routes.el ends here
