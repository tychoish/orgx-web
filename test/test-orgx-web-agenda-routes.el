;;; test-orgx-web-agenda-routes.el --- ERT tests for orgx-web-agenda-routes -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests read-only SSR routes, JSON resource routes, 400/404/405 status
;; handling, entry detail validation, and `orgx-agenda' app lifecycle.

;;; Code:

(require 'ert)
(require 'json)
(require 'orgx-web)
(require 'orgx-web-agenda)

(defun test-orgx-web-agenda-routes--parse (resp)
  "Decode JSON body of RESP."
  (json-parse-string (webx-response-body resp)
                     :object-type 'plist
                     :array-type 'array
                     :null-object nil
                     :false-object :false))

(defun test-orgx-web-agenda-routes--with-env (fn)
  "Run FN with temp agenda fixtures and isolated routes."
  (let* ((dir (make-temp-file "ox-agenda-rt-" t))
         (file (expand-file-name "agenda.org" dir))
         (outside (make-temp-file "ox-agenda-out-" nil ".org"))
         (org-directory dir)
         (denote-directory nil)
         (org-agenda-files (list file))
         (org-agenda-custom-commands
          '(("dt" "Custom TODOs" todo "TODO" nil)))
         (orgx-web-agenda-default-tabs nil)
         (orgx-web-agenda-default-tab-count 4)
         (orgx-web-agenda-hidden-views nil)
         (annotated-completing-read-history (make-hash-table :test #'eq))
         (routes (orgx-web-agenda-routes)))
    (with-temp-file file
      (insert "* TODO Route test task :web:\n"
              "SCHEDULED: <2026-12-30 Wed>\n"
              ":PROPERTIES:\n:CUSTOM_ID: rt-1\n:END:\n"
              "Entry detail body.\n"))
    (with-temp-file outside (insert "* Outside\n"))
    (orgx-web-agenda-clear-cache)
    (unwind-protect
        (funcall fn routes file outside)
      (orgx-web-agenda-clear-cache)
      (when-let* ((b (get-file-buffer file)))
        (with-current-buffer b (set-buffer-modified-p nil))
        (kill-buffer b))
      (ignore-errors (delete-file outside))
      (ignore-errors (delete-directory dir t)))))

(ert-deftest test-orgx-web-agenda-routes-ssr-and-json ()
  (test-orgx-web-agenda-routes--with-env
   (lambda (routes file _outside)
     ;; SSR index and view route set last-view cookie and omit redundant tab bar.
     (let ((idx (webx-dispatch routes
                               (webx-request-create :method 'GET :path "/"
                                                    :prefix "/agenda"
                                                    :query '(("span" . "day") ("date" . "2026-12-30"))))))
       (should (= (webx-response-status idx) 200))
       (should (string-search "Route test task" (webx-response-body idx)))
       (should-not (string-search "oa-view-tabs" (webx-response-body idx)))
       (should (string-search "oa-filter-popover" (webx-response-body idx)))
       (should (string-search "orgx-agenda-last-view="
                              (or (cdr (assoc "Set-Cookie" (webx-response-headers idx))) ""))))
     ;; Last view cookie selects default view on /.
     (let ((cookie-idx (webx-dispatch routes
                                      (webx-request-create :method 'GET :path "/"
                                                           :prefix "/agenda"
                                                           :headers '(("Cookie" . "orgx-agenda-last-view=dt"))))))
       (should (= (webx-response-status cookie-idx) 200))
       (should (string-search "data-oa-view=\"dt\"" (webx-response-body cookie-idx))))
     ;; Empty search view returns hint without interactive prompting.
     (let* ((s-resp (webx-dispatch routes
                                   (webx-request-create :method 'GET :path "/api/views/s")))
            (s-data (test-orgx-web-agenda-routes--parse s-resp)))
       (should (= (webx-response-status s-resp) 200))
       (should (= (plist-get s-data :totalCount) 0))
       (should (stringp (plist-get s-data :hint))))
     ;; Cancel endpoint responds cleanly for unknown jobs.
     (let* ((c-resp (webx-dispatch routes
                                   (webx-request-create :method 'POST :path "/api/jobs/missing/cancel")))
            (c-data (test-orgx-web-agenda-routes--parse c-resp)))
       (should (= (webx-response-status c-resp) 200))
       (should (eq (plist-get c-data :cancelled) :false)))
     ;; Async responder dispatches via orgx-web-agenda-render-view-async and returns :async.
     (let* ((delivered nil)
            (orgx-web-agenda-async-mode 'timer)
            (async-req (webx-request-create
                        :method 'GET
                        :path "/api/views/a"
                        :query '(("span" . "day") ("date" . "2026-12-30")))))
       (orgx-web-agenda-clear-cache)
       (setf (webx-request-state async-req)
             (list :webx-respond (lambda (_req r) (setq delivered r))))
       (should (eq (webx-dispatch routes async-req) :async))
       (let ((deadline (+ (float-time) 5.0)))
         (while (and (null delivered) (< (float-time) deadline))
           (accept-process-output nil 0.05)))
       (should delivered)
       (should (= (webx-response-status delivered) 200))
       (should (>= (plist-get (test-orgx-web-agenda-routes--parse delivered) :totalCount) 1)))
     (let ((vw (webx-dispatch routes
                              (webx-request-create :method 'GET :path "/v/dt"
                                                   :prefix "/agenda"))))
       (should (= (webx-response-status vw) 200))
       (should (string-search "Custom TODOs" (webx-response-body vw))))
     ;; JSON catalog and view snapshot.
     (let* ((cat-resp (webx-dispatch routes
                                     (webx-request-create :method 'GET :path "/api/views")))
            (cat (test-orgx-web-agenda-routes--parse cat-resp)))
       (should (= (webx-response-status cat-resp) 200))
       (should (vectorp (plist-get cat :views)))
       (should (vectorp (plist-get cat :defaultTabs)))
       (should (stringp (plist-get cat :defaultView))))
     (let* ((v-resp (webx-dispatch routes
                                   (webx-request-create :method 'GET :path "/api/views/a"
                                                        :query '(("span" . "day") ("date" . "2026-12-30")))))
            (snap (test-orgx-web-agenda-routes--parse v-resp)))
       (should (= (webx-response-status v-resp) 200))
       (should (>= (plist-get snap :totalCount) 1)))
     ;; Entry detail endpoint.
     (let* ((e-resp (webx-dispatch routes
                                   (webx-request-create :method 'GET :path "/api/entries/rt-1"
                                                        :query `(("file" . ,file)))))
            (detail (test-orgx-web-agenda-routes--parse e-resp)))
       (should (= (webx-response-status e-resp) 200))
       (should (equal (plist-get detail :customId) "rt-1"))
       (should (string-search "Entry detail body" (plist-get detail :body)))))))

(ert-deftest test-orgx-web-agenda-routes-delete-gated-by-allow-mutations ()
  (test-orgx-web-agenda-routes--with-env
   (lambda (routes file outside)
     (let ((orgx-web-allow-task-mutations nil))
       (should (= (webx-response-status
                   (webx-dispatch routes
                                  (webx-request-create :method 'DELETE :path "/api/entries/rt-1"
                                                       :query `(("file" . ,file)))))
                  403)))
     (let ((orgx-web-allow-task-mutations t))
       ;; Out-of-root file rejected with 400.
       (should (= (webx-response-status
                   (webx-dispatch routes
                                  (webx-request-create :method 'DELETE :path "/api/entries/rt-1"
                                                       :query `(("file" . ,outside)))))
                  400))
       ;; Allowed deletion removes heading and returns 200.
       (let* ((resp (webx-dispatch routes
                                   (webx-request-create :method 'DELETE :path "/api/entries/rt-1"
                                                        :query `(("file" . ,file)))))
              (data (test-orgx-web-agenda-routes--parse resp)))
         (should (= (webx-response-status resp) 200))
         (should (eq (plist-get data :ok) t))
         (should (equal (plist-get data :id) "rt-1"))
         (should-not (string-search "Route test task"
                                    (with-temp-buffer
                                      (insert-file-contents file)
                                      (buffer-string)))))
       ;; Deleting missing heading returns 404.
       (should (= (webx-response-status
                   (webx-dispatch routes
                                  (webx-request-create :method 'DELETE :path "/api/entries/rt-1"
                                                       :query `(("file" . ,file)))))
                  404))))))

(ert-deftest test-orgx-web-agenda-routes-errors-and-readonly-405 ()
  (test-orgx-web-agenda-routes--with-env
   (lambda (routes _file outside)
     ;; 404 unknown views.
     (should (= (webx-response-status
                 (webx-dispatch routes
                                (webx-request-create :method 'GET :path "/v/nope"
                                                     :prefix "/agenda")))
                404))
     (should (= (webx-response-status
                 (webx-dispatch routes
                                (webx-request-create :method 'GET :path "/api/views/nope")))
                404))
     ;; 400 invalid params and out-of-root file.
     (should (= (webx-response-status
                 (webx-dispatch routes
                                (webx-request-create :method 'GET :path "/api/views/a"
                                                     :query '(("span" . "year")))))
                400))
     (should (= (webx-response-status
                 (webx-dispatch routes
                                (webx-request-create :method 'GET :path "/api/entries/rt-1"
                                                     :query `(("file" . ,outside)))))
                400))
     ;; 405 on write methods (read-only contract).
     (dolist (m '(POST PUT PATCH DELETE))
       (should (= (webx-response-status
                   (webx-dispatch routes
                                  (webx-request-create :method m :path "/api/views")))
                  405))))))

(ert-deftest test-orgx-web-agenda-app-registration-and-lifecycle ()
  (let ((orig-hooks orgx-web-tasks--hooks-installed)
        (orig-refcount orgx-web-tasks--hooks-refcount)
        (orig-inv orgx-web-tasks--invalidation-hooks)
        (orig-hub orgx-web-tasks--hub))
    (unwind-protect
        (progn
          (setq orgx-web-tasks--hooks-installed nil
                orgx-web-tasks--hooks-refcount 0
                orgx-web-tasks--invalidation-hooks nil)
          (let ((app (webx-apps-get 'orgx-agenda)))
            (should app)
            (should (equal (webx-app-prefix app) "/agenda")))
          (orgx-web-agenda--on-start (webx-ws-hub-create))
          (should (= orgx-web-tasks--hooks-refcount 1))
          (should (memq #'orgx-web-agenda-clear-cache
                        orgx-web-tasks--invalidation-hooks))
          (orgx-web-agenda--on-stop)
          (should (= orgx-web-tasks--hooks-refcount 0))
          (should-not (memq #'orgx-web-agenda-clear-cache
                            orgx-web-tasks--invalidation-hooks)))
      (setq orgx-web-tasks--hooks-installed orig-hooks
            orgx-web-tasks--hooks-refcount orig-refcount
            orgx-web-tasks--invalidation-hooks orig-inv
            orgx-web-tasks--hub orig-hub))))

(provide 'test-orgx-web-agenda-routes)
;;; test-orgx-web-agenda-routes.el ends here
