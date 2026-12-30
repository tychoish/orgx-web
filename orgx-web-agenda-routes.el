;;; orgx-web-agenda-routes.el --- Read-only HTTP and JSON routes for orgx-agenda -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Exposes read-only SSR HTML and JSON resource routes for the Org-Agenda
;; web application.  Write methods return 405 with an `Allow' header via
;; `webx-resource-routes'.

;;; Code:

(require 'orgx-web-agenda-model)
(require 'orgx-web-agenda-ui)
(require 'webx)
(require 'webx-resource)

(defun orgx-web-agenda-routes--html-view (request key)
  "Render SSR HTML agenda view KEY for REQUEST."
  (condition-case err
      (let* ((catalog (orgx-web-agenda-views-payload))
             (view-key (if (and key (not (string-empty-p key)))
                           key
                         (plist-get catalog :defaultView)))
             (span (webx-request-query-param request "span"))
             (date (webx-request-query-param request "date"))
             (query (webx-request-query-param request "q"))
             (snapshot (orgx-web-agenda-render-view
                        view-key :span span :date date :query query)))
        (webx-html (orgx-web-agenda-ui-page
                    (webx-request-prefix request) catalog snapshot)))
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
  (orgx-web-agenda-views-payload))

(defun orgx-web-agenda-routes-api-view (request)
  "Return rendered agenda snapshot JSON for resource `:id' in REQUEST."
  (condition-case err
      (let ((key (webx-request-param request "id"))
            (span (webx-request-query-param request "span"))
            (date (webx-request-query-param request "date"))
            (query (webx-request-query-param request "q")))
        (orgx-web-agenda-render-view key :span span :date date :query query))
    (orgx-web-agenda-not-found
     (webx-error 404 (format "Unknown agenda view: %s" (or (cadr err) ""))))
    (user-error
     (webx-error 400 (error-message-string err)))))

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

(defun orgx-web-agenda-routes ()
  "Return the list of read-only `webx-route' objects for Orgx Agenda Web."
  (append
   (list
    (webx-route 'GET "/" #'orgx-web-agenda-routes-index 'agenda-index)
    (webx-route 'GET "/v/:key" #'orgx-web-agenda-routes-view-html 'agenda-view)
    (webx-route 'GET "/api/entries/:id" #'orgx-web-agenda-routes-api-entry 'agenda-entry))
   (webx-resource-routes
    "/api/views"
    :list #'orgx-web-agenda-routes-api-views
    :get #'orgx-web-agenda-routes-api-view)))

(provide 'orgx-web-agenda-routes)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda-routes.el ends here
