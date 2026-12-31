;;; orgx-web-tasks.el --- Collapsible Org task tree model for orgx-web -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Parses Org files into an mtime-cached JSON-encodable heading and task
;; tree with drawer extraction, session-capture markers, `after-save-hook'
;; invalidation, WebSocket broadcasts on topic "tasks", and opt-in TODO
;; state toggling.

;;; Code:

(require 'cl-lib)
(require 'map)
(require 'org)
(require 'org-element)
(require 'seq)
(require 'subr-x)
(require 'logx)
(require 'webx-server)

(defvar orgx-web-tasks--cache (make-hash-table :test #'equal)
  "Map from expanded Org file path to cached task tree plist.")

(defvar orgx-web-tasks--session-captures (make-hash-table :test #'equal)
  "Map from expanded Org file path to list of captured headline strings.")

(defvar orgx-web-tasks--hub nil
  "Optional `webx-ws-hub' notified when Org task files change.")

(defvar orgx-web-tasks--hooks-installed nil
  "Non-nil when `orgx-web-tasks--after-save' is on `after-save-hook'.")

(defvar orgx-web-tasks--hooks-refcount 0
  "Number of active apps sharing `orgx-web-tasks--after-save'.")

(defvar orgx-web-tasks--invalidation-hooks nil
  "Functions called with expanded FILE (or nil) on cache invalidation.")

(defun orgx-web-tasks-set-hub (hub)
  "Set the `webx-ws-hub' used for `tasks:updated' broadcasts to HUB."
  (setq orgx-web-tasks--hub hub))

(defun orgx-web-tasks-add-invalidation-hook (fn)
  "Register FN to be called whenever task caches are invalidated."
  (cl-pushnew fn orgx-web-tasks--invalidation-hooks :test #'eq))

(defun orgx-web-tasks-remove-invalidation-hook (fn)
  "Unregister FN from `orgx-web-tasks--invalidation-hooks'."
  (setq orgx-web-tasks--invalidation-hooks
        (delq fn orgx-web-tasks--invalidation-hooks)))

(defun orgx-web-tasks-broadcast-agenda (&optional file)
  "Broadcast an `agenda:updated' event for optional FILE on topic \"agenda\"."
  (when orgx-web-tasks--hub
    (let ((expanded (and file (expand-file-name file))))
      (webx-ws-broadcast
       orgx-web-tasks--hub
       "agenda"
       (if expanded
           (list :type "agenda:updated" :file expanded)
         (list :type "agenda:updated"))))))

(defun orgx-web-tasks--normalize-title (text)
  "Normalize heading or capture TEXT for session-capture matching.
When TEXT starts as an Org heading, delegates parsing to `org-get-heading'
so buffer and configured `org-todo-keywords' are respected."
  (let* ((trimmed (string-trim (or text "")))
         (first-line (or (car (split-string trimmed "\n" t)) "")))
    (if (string-prefix-p "*" first-line)
        (with-temp-buffer
          (insert first-line)
          (delay-mode-hooks (org-mode))
          (goto-char (point-min))
          (string-trim (or (ignore-errors (org-get-heading t t t t)) first-line)))
      (string-trim first-line))))

(defun orgx-web-tasks-record-capture (file text)
  "Record TEXT captured into FILE for session-capture highlighting."
  (when (and file text)
    (let* ((expanded (expand-file-name file))
           (norm (orgx-web-tasks--normalize-title text)))
      (unless (string-empty-p norm)
        (let ((existing (map-elt orgx-web-tasks--session-captures expanded)))
          (unless (member norm existing)
            (setf (map-elt orgx-web-tasks--session-captures expanded)
                  (cons norm existing))))
        (orgx-web-tasks-invalidate expanded)))))

(defun orgx-web-tasks-clear-session-captures (&optional file)
  "Clear recorded session captures for FILE, or all files when nil."
  (if file
      (map-delete orgx-web-tasks--session-captures (expand-file-name file))
    (clrhash orgx-web-tasks--session-captures)))

(defun orgx-web-tasks--session-captured-p (file title)
  "Return non-nil when TITLE was recorded as captured in FILE."
  (let ((entries (map-elt orgx-web-tasks--session-captures
                          (expand-file-name file)))
        (norm (orgx-web-tasks--normalize-title title)))
    (and entries
         (not (string-empty-p norm))
         (member norm entries))))

(defun orgx-web-tasks-invalidate (&optional file broadcast)
  "Invalidate cached task tree for FILE (or all files when nil).
When BROADCAST is non-nil and a WebSocket hub is attached, broadcast
`tasks:updated' on topic \"tasks\" and `agenda:updated' on \"agenda\"."
  (let ((expanded (and file (expand-file-name file))))
    (if expanded
        (map-delete orgx-web-tasks--cache expanded)
      (clrhash orgx-web-tasks--cache))
    (dolist (fn orgx-web-tasks--invalidation-hooks)
      (funcall fn expanded))
    (when (and broadcast orgx-web-tasks--hub)
      (webx-ws-broadcast
       orgx-web-tasks--hub
       "tasks"
       (if expanded
           (list :type "tasks:updated" :file expanded)
         (list :type "tasks:updated")))
      (orgx-web-tasks-broadcast-agenda expanded))))

(defun orgx-web-tasks--after-save ()
  "Invalidate task cache and notify subscribers when an Org file saves."
  (when (and buffer-file-name
             (string-suffix-p ".org" buffer-file-name))
    (orgx-web-tasks-invalidate buffer-file-name t)))

(defun orgx-web-tasks-install-hooks ()
  "Install `after-save-hook' invalidation for Org files (ref-counted)."
  (setq orgx-web-tasks--hooks-refcount (1+ (max 0 orgx-web-tasks--hooks-refcount)))
  (unless orgx-web-tasks--hooks-installed
    (add-hook 'after-save-hook #'orgx-web-tasks--after-save)
    (setq orgx-web-tasks--hooks-installed t)))

(defun orgx-web-tasks-remove-hooks ()
  "Decrement hook ref-count and remove `after-save-hook' when it reaches zero."
  (setq orgx-web-tasks--hooks-refcount (max 0 (1- orgx-web-tasks--hooks-refcount)))
  (when (= orgx-web-tasks--hooks-refcount 0)
    (remove-hook 'after-save-hook #'orgx-web-tasks--after-save)
    (setq orgx-web-tasks--hooks-installed nil)))

(defun orgx-web-tasks--timestamp-string (ts)
  "Format Org timestamp element TS to string, or nil."
  (when ts
    (org-element-property :raw-value ts)))

(defun orgx-web-tasks--extract-section (headline source)
  "Return plist (:body STR :drawers VEC) for HEADLINE's direct section.
SOURCE is the full Org buffer string used for raw drawer/body slicing."
  (let ((body-parts nil)
        (drawers nil))
    (when-let* ((section (seq-find (lambda (child)
                                     (eq (org-element-type child) 'section))
                                   (org-element-contents headline))))
      (dolist (el (org-element-contents section))
        (pcase (org-element-type el)
          ('planning nil)
          ('property-drawer
           (let ((props nil))
             (dolist (np (org-element-contents el))
               (when (eq (org-element-type np) 'node-property)
                 (push (list :key (org-element-property :key np)
                             :value (or (org-element-property :value np) ""))
                       props)))
             (when props
               (push (list :name "PROPERTIES"
                           :properties (vconcat (nreverse props))
                           :text "")
                     drawers))))
          ('drawer
           (let* ((name (org-element-property :drawer-name el))
                  (cbeg (org-element-property :contents-begin el))
                  (cend (org-element-property :contents-end el))
                  (text (if (and cbeg cend (<= cbeg cend))
                            (string-trim (substring source (1- cbeg) (1- cend)))
                          "")))
             (push (list :name (or name "DRAWER")
                         :properties []
                         :text text)
                   drawers)))
          (_
           (let* ((beg (org-element-property :begin el))
                  (end (org-element-property :end el))
                  (txt (if (and beg end (<= beg end))
                           (string-trim (substring source (1- beg) (1- end)))
                         "")))
             (unless (string-empty-p txt)
               (push txt body-parts)))))))
    (list :body (mapconcat #'identity (nreverse body-parts) "\n\n")
          :drawers (vconcat (nreverse drawers)))))

(defun orgx-web-tasks--headline-to-node (headline file parent-path source)
  "Convert Org HEADLINE element in FILE into a JSON-encodable plist.
PARENT-PATH is the list of ancestor heading titles.  SOURCE is the
buffer string."
  (let* ((title (or (org-element-property :raw-value headline) ""))
         (level (org-element-property :level headline))
         (todo (org-element-property :todo-keyword headline))
         (todo-type (org-element-property :todo-type headline))
         (priority-char (org-element-property :priority headline))
         (priority (when priority-char (char-to-string priority-char)))
         (tags (or (org-element-property :tags headline) nil))
         (custom-id (org-element-property :CUSTOM_ID headline))
         (org-id (org-element-property :ID headline))
         (begin (org-element-property :begin headline))
         (scheduled (orgx-web-tasks--timestamp-string
                     (org-element-property :scheduled headline)))
         (deadline (orgx-web-tasks--timestamp-string
                    (org-element-property :deadline headline)))
         (path-list (append parent-path (list title)))
         (headline-path (mapconcat #'identity path-list "/"))
         (section (orgx-web-tasks--extract-section headline source))
         (id (or org-id custom-id (format "%s:%d" (file-name-nondirectory file) begin)))
         (children
          (seq-map (lambda (child)
                     (orgx-web-tasks--headline-to-node child file path-list source))
                   (seq-filter (lambda (el)
                                 (eq (org-element-type el) 'headline))
                               (org-element-contents headline)))))
    (list :id id
          :customId (or custom-id "")
          :orgId (or org-id "")
          :pos begin
          :file file
          :fileName (file-name-nondirectory file)
          :headlinePath headline-path
          :level level
          :title title
          :todo (or todo "")
          :todoType (if todo-type (symbol-name todo-type) "")
          :priority (or priority "")
          :tags (vconcat tags)
          :scheduled (or scheduled "")
          :deadline (or deadline "")
          :body (plist-get section :body)
          :drawers (plist-get section :drawers)
          :children (vconcat children)
          :sessionCaptured (if (orgx-web-tasks--session-captured-p file title)
                               t
                             :false))))

(defun orgx-web-tasks--parse-source (source file mtime size)
  "Parse Org text SOURCE for FILE with MTIME and SIZE into a task tree plist."
  (let ((keywords nil)
        (tree nil))
    (with-temp-buffer
      (insert source)
      (delay-mode-hooks (org-mode))
      (setq keywords (copy-sequence (or org-todo-keywords-1 '("TODO" "DONE"))))
      (let ((ast (org-element-parse-buffer)))
        (setq tree
              (vconcat
               (seq-map (lambda (el)
                          (orgx-web-tasks--headline-to-node el file nil source))
                        (seq-filter (lambda (el)
                                      (eq (org-element-type el) 'headline))
                                    (org-element-contents ast)))))))
    (list :file file
          :fileName (file-name-nondirectory file)
          :mtime mtime
          :size size
          :todoKeywords (vconcat keywords)
          :headings tree)))

(defun orgx-web-tasks--parse-file (file)
  "Parse FILE into (:tree VEC :todoKeywords VEC :mtime TIME :size SIZE)."
  (let* ((expanded (expand-file-name file))
         (attrs (file-attributes expanded))
         (mtime (and attrs (file-attribute-modification-time attrs)))
         (size (and attrs (file-attribute-size attrs)))
         (source (with-temp-buffer
                   (insert-file-contents expanded)
                   (buffer-string))))
    (orgx-web-tasks--parse-source source expanded mtime size)))

(defun orgx-web-tasks-tree (file)
  "Return mtime-cached task tree plist for FILE, or nil if missing."
  (when (and file (file-readable-p file) (not (file-directory-p file)))
    (let* ((expanded (expand-file-name file))
           (attrs (file-attributes expanded))
           (mtime (file-attribute-modification-time attrs))
           (size (file-attribute-size attrs))
           (cached (map-elt orgx-web-tasks--cache expanded))
           (live-buf (get-file-buffer expanded)))
      ;; Bypass stale disk cache when a live buffer has unsaved edits.
      (if (and (not (and live-buf (buffer-modified-p live-buf)))
               cached
               (equal (plist-get cached :mtime) mtime)
               (equal (plist-get cached :size) size))
          (orgx-web-tasks--retag-session-captures expanded cached)
        (let ((parsed (if (and live-buf (buffer-modified-p live-buf))
                          (orgx-web-tasks--parse-buffer live-buf expanded)
                        (orgx-web-tasks--parse-file expanded))))
          (unless (and live-buf (buffer-modified-p live-buf))
            (setf (map-elt orgx-web-tasks--cache expanded) parsed))
          parsed)))))

(defun orgx-web-tasks--parse-buffer (buffer file)
  "Parse live BUFFER representing FILE into a task tree plist."
  (let ((source (with-current-buffer buffer
                  (org-with-wide-buffer (buffer-string)))))
    (orgx-web-tasks--parse-source source file nil (length source))))

(defun orgx-web-tasks--retag-node (file node)
  "Return a shallow copy of NODE with fresh `:sessionCaptured' for FILE."
  (let ((copy (copy-sequence node))
        (children (plist-get node :children)))
    (setq copy (plist-put copy :sessionCaptured
                          (if (orgx-web-tasks--session-captured-p
                               file (plist-get node :title))
                              t
                            :false)))
    (when children
      (setq copy (plist-put copy :children
                            (vconcat
                             (seq-map (lambda (c)
                                        (orgx-web-tasks--retag-node file c))
                                      children)))))
    copy))

(defun orgx-web-tasks--retag-session-captures (file entry)
  "Return cached ENTRY with refreshed `:sessionCaptured' flags for FILE."
  (let ((copy (copy-sequence entry)))
    (plist-put copy :headings
               (vconcat
                (seq-map (lambda (n) (orgx-web-tasks--retag-node file n))
                         (plist-get entry :headings))))))

(defun orgx-web-tasks--public-entry (entry)
  "Strip non-JSON fields from parsed file ENTRY."
  (list :file (plist-get entry :file)
        :fileName (plist-get entry :fileName)
        :todoKeywords (plist-get entry :todoKeywords)
        :headings (plist-get entry :headings)))

(defun orgx-web-tasks--readable-files (files)
  "Return deduplicated expanded paths for readable non-directory FILES."
  (delete-dups
   (seq-filter (lambda (f)
                 (and (file-readable-p f)
                      (not (file-directory-p f))))
               (seq-map #'expand-file-name
                        (seq-filter (lambda (f)
                                      (and (stringp f)
                                           (not (string-empty-p f))))
                                    files)))))

(cl-defun orgx-web-tasks-snapshot (files &key active-file active-headline)
  "Build JSON-encodable snapshot plist across FILES.
ACTIVE-FILE and ACTIVE-HEADLINE record the current shell target."
  (let* ((unique (orgx-web-tasks--readable-files files))
         (entries (delq nil
                        (seq-map (lambda (f)
                                   (when-let* ((tree (orgx-web-tasks-tree f)))
                                     (orgx-web-tasks--public-entry tree)))
                                 unique))))
    (list :activeFile (or active-file "")
          :activeHeadline (or active-headline "")
          :files (vconcat entries))))

(define-error 'orgx-web-tasks-not-found "Org heading not found" 'user-error)

(defun orgx-web-tasks--locate-heading (target-spec)
  "Return buffer position of heading matching TARGET-SPEC, or nil.
TARGET-SPEC is a plist accepting `:id', `:customId', `:orgId',
`:headlinePath', or `:pos'."
  (let ((target-id (plist-get target-spec :id))
        (custom-id (plist-get target-spec :customId))
        (org-id (plist-get target-spec :orgId))
        (pos (plist-get target-spec :pos))
        (hl-path (plist-get target-spec :headlinePath))
        (found nil))
    (when (and (not found) custom-id (not (string-empty-p custom-id)))
      (org-map-entries
       (lambda ()
         (when (and (not found)
                    (equal (org-entry-get nil "CUSTOM_ID") custom-id))
           (setq found (point))))))
    (when (and (not found) org-id (not (string-empty-p org-id)))
      (org-map-entries
       (lambda ()
         (when (and (not found)
                    (equal (org-entry-get nil "ID") org-id))
           (setq found (point))))))
    (when (and (not found) target-id (not (string-empty-p target-id)))
      (org-map-entries
       (lambda ()
         (when (and (not found)
                    (or (equal (org-entry-get nil "ID") target-id)
                        (equal (org-entry-get nil "CUSTOM_ID") target-id)))
           (setq found (point))))))
    (when (and (not found) hl-path (not (string-empty-p hl-path)))
      (org-map-entries
       (lambda ()
         (when (and (not found)
                    (equal (mapconcat #'identity (org-get-outline-path t) "/")
                           hl-path))
           (setq found (point))))))
    (when (and (not found) (integerp pos) (> pos 0) (<= pos (point-max)))
      (goto-char pos)
      (when (org-at-heading-p)
        (setq found (point))))
    found))

(defun orgx-web-tasks-set-todo (file target-spec &optional new-state)
  "Set TODO state for heading identified by TARGET-SPEC in FILE.
TARGET-SPEC is a plist accepting `:customId', `:orgId', `:pos', or
`:headlinePath'.  When NEW-STATE is nil or empty, cycle with
`org-todo'.  Returns plist (:file F :title T :todo NEW :headlinePath P)
or signals `user-error'."
  (let ((expanded (expand-file-name file)))
    (unless (file-readable-p expanded)
      (user-error "Org file not readable: %s" expanded))
    (let ((already-open (get-file-buffer expanded)))
      (when (and already-open (buffer-modified-p already-open))
        (user-error "Buffer has unsaved edits: %s" expanded))
      (let* ((buf (or already-open (find-file-noselect expanded t)))
             (opened-here (not already-open)))
        (unwind-protect
            (with-current-buffer buf
              (unless (derived-mode-p 'org-mode)
                (org-mode))
              (save-excursion
                (org-with-wide-buffer
                 (let ((found (orgx-web-tasks--locate-heading target-spec)))
                   (unless found
                     (signal 'orgx-web-tasks-not-found
                             (list (format "Heading not found in %s"
                                           (file-name-nondirectory expanded)))))
                   (goto-char found)
                   (org-back-to-heading t)
                   (let ((arg (and (stringp new-state)
                                   (not (string-empty-p new-state))
                                   new-state)))
                     (when (and arg (not (member arg org-todo-keywords-1)))
                       (user-error "Unknown TODO keyword: %s" arg))
                     (let ((org-use-fast-todo-selection nil)
                           (org-log-done nil))
                       (if arg
                           (org-todo arg)
                         (org-todo))))
                   (let* ((todo (or (org-get-todo-state) ""))
                          (title (org-get-heading t t t t))
                          (path (mapconcat #'identity (org-get-outline-path t) "/")))
                     (save-buffer)
                     (unless orgx-web-tasks--hooks-installed
                       (orgx-web-tasks-invalidate expanded t))
                     (logx-info :cat 'orgx-web :msg "Updated task TODO state"
                                :file expanded :title title :todo todo)
                     (list :file expanded
                           :title title
                           :todo todo
                           :headlinePath path))))))
          (when (and opened-here (buffer-live-p buf))
            (with-current-buffer buf (set-buffer-modified-p nil))
            (kill-buffer buf)))))))

(defun orgx-web-tasks-delete-entry (file target-spec)
  "Delete heading identified by TARGET-SPEC from FILE.
TARGET-SPEC is a plist accepting `:id', `:customId', `:orgId',
`:headlinePath', or `:pos'.  Refuses to mutate a live buffer with
unsaved edits.  Returns plist (:ok t :file F :title T :headlinePath P)."
  (let ((expanded (expand-file-name file)))
    (unless (file-readable-p expanded)
      (user-error "Org file not readable: %s" expanded))
    (let ((already-open (get-file-buffer expanded)))
      (when (and already-open (buffer-modified-p already-open))
        (user-error "Buffer has unsaved edits: %s" expanded))
      (let* ((buf (or already-open (find-file-noselect expanded t)))
             (opened-here (not already-open)))
        (unwind-protect
            (with-current-buffer buf
              (unless (derived-mode-p 'org-mode)
                (org-mode))
              (save-excursion
                (org-with-wide-buffer
                 (let ((found (orgx-web-tasks--locate-heading target-spec)))
                   (unless found
                     (signal 'orgx-web-tasks-not-found
                             (list (format "Heading not found in %s"
                                           (file-name-nondirectory expanded)))))
                   (goto-char found)
                   (org-back-to-heading t)
                   (let* ((beg (point))
                          (title (org-get-heading t t t t))
                          (path (mapconcat #'identity (org-get-outline-path t) "/"))
                          (end (save-excursion
                                 (org-end-of-subtree t t)
                                 (point))))
                     (delete-region beg end)
                     (save-buffer)
                     (unless orgx-web-tasks--hooks-installed
                       (orgx-web-tasks-invalidate expanded t))
                     (logx-info :cat 'orgx-web :msg "Deleted Org entry"
                                :file expanded :title title)
                     (list :ok t
                           :file expanded
                           :title title
                           :headlinePath path))))))
          (when (and opened-here (buffer-live-p buf))
            (with-current-buffer buf (set-buffer-modified-p nil))
            (kill-buffer buf)))))))

(provide 'orgx-web-tasks)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-tasks.el ends here
