;;; orgx-web-agenda.el --- Mountable read-only org-agenda app on webx -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Registers the read-only `orgx-agenda' web application mounted at
;; `/agenda' on `webx-apps', sharing Org path validation, ref-counted
;; save hooks, and WebSocket broadcasts with `orgx-web'.  Loading this
;; file never starts servers or hooks.

;;; Code:

(require 'webx-apps)
(require 'orgx-web-agenda-model)
(require 'orgx-web-agenda-routes)
(require 'orgx-web-tasks)

(defconst orgx-web-agenda--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Package directory containing browser assets.")

(defcustom orgx-web-agenda-prefix "/agenda"
  "Mount prefix for the Orgx Agenda Web application."
  :type 'string
  :group 'orgx-web-agenda)

(defun orgx-web-agenda--on-start (hub)
  "Attach HUB, invalidation hook, and ref-counted save hooks on startup."
  (orgx-web-tasks-add-invalidation-hook #'orgx-web-agenda-clear-cache)
  (orgx-web-tasks-install-hooks)
  (when hub
    (orgx-web-tasks-set-hub hub)))

(defun orgx-web-agenda--on-stop ()
  "Detach invalidation hook and decrement ref-counted save hooks on stop."
  (orgx-web-tasks-remove-invalidation-hook #'orgx-web-agenda-clear-cache)
  (orgx-web-tasks-remove-hooks))

;;;###autoload
(defun orgx-web-agenda-register ()
  "Register Orgx Agenda Web routes and lifecycle hooks with webx."
  (webx-apps-register
   'orgx-agenda
   :title "Agenda"
   :prefix orgx-web-agenda-prefix
   :description "Read-only mobile Org-Agenda renderer"
   :static-dir (expand-file-name "assets/dist" orgx-web-agenda--directory)
   :ws-topics '("agenda" "tasks")
   :routes (orgx-web-agenda-routes)
   :on-start #'orgx-web-agenda--on-start
   :on-stop #'orgx-web-agenda--on-stop))

;;;###autoload
(defun orgx-web-agenda-open-browser ()
  "Ensure Orgx Agenda Web is registered and active on webx, then open it."
  (interactive)
  (unless (webx-apps-get 'orgx-agenda)
    (orgx-web-agenda-register))
  (webx-apps-start-app 'orgx-agenda)
  (webx-apps-open 'orgx-agenda))

(orgx-web-agenda-register)

(provide 'orgx-web-agenda)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda.el ends here
