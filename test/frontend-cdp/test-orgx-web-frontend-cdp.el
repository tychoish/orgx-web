;;; test-orgx-web-frontend-cdp.el --- ERT frontend CDP suite for orgx-web -*- lexical-binding: t; no-byte-compile: t; -*-

;;; Commentary:
;; Registers one `ert-deftest' per literal `(test "...")' in
;; `test/frontend/*.test.eli' without launching Chromium at load time.

;;; Code:

(require 'webx-test-browser)

(defconst test-orgx-web-frontend-cdp--root
  (expand-file-name "../.." (file-name-directory (or load-file-name buffer-file-name)))
  "Root directory of the `orgx-web' repository.")

(webx-test-define-frontend-suite orgx-web-frontend-cdp
  :root test-orgx-web-frontend-cdp--root
  :skip-build t)

(provide 'test-orgx-web-frontend-cdp)
;;; test-orgx-web-frontend-cdp.el ends here
