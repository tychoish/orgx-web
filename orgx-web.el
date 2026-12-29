;;; orgx-web.el --- Mobile capture shell and Org task explorer on webx -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1") (org "9.6") (orgx "0.1.0") (webx "0.1.0") (logx "0.2.0"))
;; Keywords: hypermedia, outlines, org, capture
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; A mountable web interface for `orgx-capture-shell' and collapsible Org
;; task exploration, built on `webx'.  Register explicitly with
;; `orgx-web-register'.  Loading this library does not start or modify the
;; shared webx server.

;;; Code:

(require 'webx-apps)
(require 'orgx-web-routes)
(require 'orgx-web-shell)
(require 'orgx-web-tasks)

(defconst orgx-web--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Package directory containing browser assets.")

(defgroup orgx-web nil
  "Mobile-friendly Org capture shell and task explorer on webx."
  :group 'orgx
  :prefix "orgx-web-")

(defcustom orgx-web-prefix "/capture"
  "Mount prefix for the Orgx Capture Web application."
  :type 'string)

(defcustom orgx-web-task-files nil
  "Additional Org files shown by default in the Task Explorer.
When nil, the Task Explorer displays the active shell target file,
the resolved default target file (e.g. `agentic.org') when it exists,
and recently captured files."
  :type '(repeat file))

(defcustom orgx-web-allow-task-mutations nil
  "Whether browser requests may toggle TODO states via `/api/tasks/todo'."
  :type 'boolean)

(defun orgx-web--ws-handler (client text hub)
  "Forward WebSocket frame TEXT from CLIENT on HUB to `orgx-web-shell'."
  (unless (eq orgx-web-tasks--hub hub)
    (orgx-web-tasks-set-hub hub))
  (orgx-web-shell-handle-ws client text hub))

;;;###autoload
(defun orgx-web-register ()
  "Register Orgx Capture Web routes with the shared webx app registry."
  (webx-apps-register
   'orgx-web
   :title "Capture"
   :prefix orgx-web-prefix
   :description "Mobile Org capture shell and collapsible task explorer"
   :static-dir (expand-file-name "assets/dist" orgx-web--directory)
   :ws-topics '("tasks")
   :ws-handler #'orgx-web--ws-handler
   :routes (orgx-web-routes)))

;;;###autoload
(defun orgx-web-start ()
  "Register Orgx Capture Web and start webx unless already running."
  (interactive)
  (orgx-web-shell-ensure-controller)
  (orgx-web-tasks-install-hooks)
  (orgx-web-register)
  (unless (webx-apps-ws-hub)
    (webx-apps-start))
  (when-let* ((hub (webx-apps-ws-hub)))
    (orgx-web-tasks-set-hub hub)
    (orgx-web-shell-attach-hub hub)))

;;;###autoload
(defun orgx-web-stop ()
  "Unmount Orgx Capture Web from webx and remove task cache hooks."
  (interactive)
  (orgx-web-tasks-remove-hooks)
  (orgx-web-tasks-set-hub nil)
  (orgx-web-shell-detach-hub)
  (webx-apps-unregister 'orgx-web))

;;;###autoload
(defun orgx-web-open-browser ()
  "Start Orgx Capture Web if necessary and open its browser page."
  (interactive)
  (orgx-web-start)
  (webx-apps-open 'orgx-web))

(declare-function webx-build-frontend "webx-build" (&optional directory))
(declare-function webx-check-frontend "webx-build" (&optional directory))
(declare-function webx-test-frontend "webx-build" (&optional directory))

;;;###autoload
(defun orgx-web-build-frontend ()
  "Compile and bundle Orgx Capture Web frontend assets using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-build-frontend orgx-web--directory))

;;;###autoload
(defun orgx-web-check-frontend ()
  "Check Orgx Capture Web Eliscript frontend modules using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-check-frontend orgx-web--directory))

;;;###autoload
(defun orgx-web-test-frontend ()
  "Build and test Orgx Capture Web frontend modules using `webx-build'."
  (interactive)
  (require 'webx-build)
  (webx-test-frontend orgx-web--directory))

(provide 'orgx-web)
;;; orgx-web.el ends here
