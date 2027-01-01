;;; test-orgx-web-manifest.el --- Tests for installable apps -*- lexical-binding: t; -*-

;;; Commentary:
;; Manifest routes retain the mount prefix and serve real icons.

;;; Code:

(require 'ert)
(require 'json)
(require 'orgx-web)

(ert-deftest orgx-web-manifest-mounted-apps ()
  (dolist (app `((,(orgx-web-routes) "/custom/capture" "Capture")
                 (,(orgx-web-agenda-routes) "/custom/agenda" "Agenda")))
    (pcase-let* ((`(,routes ,prefix ,name) app)
                 (response (webx-dispatch
                            routes (webx-request-create :method 'GET
                                                       :path "/manifest.webmanifest"
                                                       :prefix prefix)))
                 (manifest (json-parse-string (webx-response-body response)
                                              :object-type 'plist
                                              :array-type 'array)))
      (should (= (webx-response-status response) 200))
      (should (equal (plist-get manifest :start_url) (concat prefix "/")))
      (should (equal (plist-get manifest :scope) (concat prefix "/")))
      (should (equal (plist-get manifest :short_name) name))
      (should (equal (plist-get manifest :display) "standalone"))
      (dolist (size '(192 512))
        (let* ((path (format "/icon-%d.png" size))
               (icon (webx-dispatch routes
                                    (webx-request-create :method 'GET :path path
                                                         :prefix prefix))))
          (should (file-readable-p (webx-response-file icon)))
          (should (equal (plist-get (aref (plist-get manifest :icons)
                                          (if (= size 192) 0 1)) :src)
                         (concat prefix path))))))))

(ert-deftest orgx-web-manifest-page-link ()
  (should (string-search "/custom/capture/manifest.webmanifest"
                         (orgx-web-ui-page "/custom/capture"))))

(provide 'test-orgx-web-manifest)
;;; test-orgx-web-manifest.el ends here
