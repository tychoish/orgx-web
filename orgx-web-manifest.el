;;; orgx-web-manifest.el --- Installable Org web apps -*- lexical-binding: t; -*-

;;; Commentary:
;; App-specific manifest settings shared by capture and agenda.

;;; Code:

(require 'webx-manifest)

(defconst orgx-web-manifest--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory containing the Org web app assets.")

(defun orgx-web-manifest-routes (name)
  "Return install manifest routes for the Org app NAME."
  (webx-manifest-routes
   :name (concat "Orgx " name) :short-name name
   :theme-color "#243e36" :background-color "#243e36"
   :icons (mapcar (lambda (size)
                    (list :path (format "/icon-%d.png" size)
                          :file (expand-file-name (format "assets/icon-%d.png" size)
                                                  orgx-web-manifest--directory)
                          :sizes (format "%dx%d" size size) :type "image/png"))
                  '(192 512))))

(provide 'orgx-web-manifest)
;;; orgx-web-manifest.el ends here
