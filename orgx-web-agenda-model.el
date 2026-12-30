;;; orgx-web-agenda-model.el --- View catalog and headless org-agenda extractor -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Enumerates built-in and custom `org-agenda' views, derives default
;; pinned tabs from `annotated-completing-read-history' under key
;; `orgx-agenda-view', executes views headlessly inside a private
;; scratch buffer, extracts structured JSON-encodable sections/items
;; from Org text properties, and caches snapshots per
;; `(view-key span date files-sig)'.

;;; Code:

(require 'calendar)
(require 'cl-lib)
(require 'logx)
(require 'map)
(require 'org)
(require 'org-agenda)
(require 'seq)
(require 'subr-x)
(require 'orgx-web-paths)
(require 'orgx-web-tasks)

(defvar orgx-agenda-builtin-views)
(defvar org-agenda-custom-commands)
(defvar annotated-completing-read-history)

(defgroup orgx-web-agenda nil
  "Read-only Org-Agenda web viewer built on webx."
  :group 'orgx-web
  :prefix "orgx-web-agenda-")

(defcustom orgx-web-agenda-default-view nil
  "Default agenda view key shown at `/agenda/'.
When nil, uses the first key from `orgx-web-agenda-default-tabs'
\(falling back to \"a\")."
  :type '(choice (const :tag "Top ranked tab" nil) string))

(defcustom orgx-web-agenda-default-tabs nil
  "Explicit list of pinned agenda view keys.
When nil, derives default pinned tabs from the most frequent entries
in `annotated-completing-read-history' under key `orgx-agenda-view'."
  :type '(repeat string))

(defcustom orgx-web-agenda-default-tab-count 4
  "Maximum number of default pinned tabs derived from usage history."
  :type 'integer)

(defcustom orgx-web-agenda-hidden-views nil
  "List of agenda view keys excluded from the web catalog."
  :type '(repeat string))

(defcustom orgx-web-agenda-cache-max-entries 32
  "Maximum number of rendered agenda snapshots retained in memory."
  :type 'integer)

(defcustom orgx-web-agenda-async-mode 'auto
  "Execution strategy for web agenda view rendering.
`auto' uses a background Emacs subprocess when running interactively
and synchronous execution in batch mode.  `subprocess' always spawns a
background worker process, `timer' yields via `run-with-timer', and
`sync' runs inline."
  :type '(choice (const :tag "Auto" auto)
                 (const :tag "Background subprocess" subprocess)
                 (const :tag "Incremental timer" timer)
                 (const :tag "Synchronous" sync)))

(defcustom orgx-web-agenda-timeout-seconds 60
  "Maximum seconds a background agenda worker may run before cancellation."
  :type 'integer)

(defvar orgx-web-agenda--jobs (make-hash-table :test #'equal)
  "Active background agenda jobs keyed by job ID.")

(defvar orgx-web-agenda--jobs-by-key (make-hash-table :test #'equal)
  "Active background agenda job IDs keyed by cache key.")

(defvar orgx-web-agenda--job-seq 0
  "Monotonic sequence counter for background agenda jobs.")

(declare-function orgx--agenda-view-settings "orgx")
(declare-function orgx--agenda-view-annotation "orgx")
(declare-function orgx--agenda-view-group "orgx")

(defconst orgx-web-agenda--fallback-builtin-views
  '(("a" "Agenda (week/day)")
    ("t" "All TODOs")
    ("m" "Match tags / props / todo")
    ("s" "Search keywords"))
  "Fallback built-in views used when `orgx-agenda-builtin-views' is absent.")

(defconst orgx-web-agenda--valid-spans
  '("day" "week" "fortnight" "month")
  "Supported agenda span values.")

(defvar orgx-web-agenda--cache (make-hash-table :test #'equal)
  "Cache mapping `(key span date query files-sig)' to rendered snapshots.")

(defvar orgx-web-agenda--buf-seq 0
  "Monotonic sequence counter for private scratch agenda buffers.")

(defun orgx-web-agenda-clear-cache (&optional _file)
  "Clear cached headless agenda snapshots."
  (clrhash orgx-web-agenda--cache))

(defun orgx-web-agenda--entry-settings (entry)
  "Return the settings alist for agenda command ENTRY, or nil."
  (if (fboundp 'orgx--agenda-view-settings)
      (orgx--agenda-view-settings entry)
    (when (>= (length entry) 3)
      (if (listp (nth 2 entry))
          (when (>= (length entry) 4) (nth 3 entry))
        (when (>= (length entry) 5) (nth 4 entry))))))

(defun orgx-web-agenda--entry-annotation (entry)
  "Return annotation string for agenda command ENTRY."
  (if (fboundp 'orgx--agenda-view-annotation)
      (orgx--agenda-view-annotation entry)
    (if (< (length entry) 3)
        "built-in"
      (let* ((type (nth 2 entry))
             (match (when (>= (length entry) 4) (nth 3 entry)))
             (match-label
              (cond
               ((and (symbolp match) (functionp match)) (symbol-name match))
               ((and (stringp match) (not (string-empty-p match))) match)))
             (settings (orgx-web-agenda--entry-settings entry))
             (header (cadr (assq 'org-agenda-overriding-header settings)))
             (files-p (assq 'org-agenda-files settings)))
        (string-join
         (delq nil
               (list (unless (listp type) (symbol-name type))
                     match-label
                     (when files-p "custom files")
                     (when (and header (not (equal header (cadr entry))))
                       header)))
         "  ")))))

(defun orgx-web-agenda--denote-entry-p (entry)
  "Return non-nil when agenda command ENTRY targets Denote files."
  (let* ((key (or (car entry) ""))
         (label (downcase (or (cadr entry) "")))
         (type (when (>= (length entry) 3) (nth 2 entry)))
         (settings (orgx-web-agenda--entry-settings entry))
         (files-form (cadr (assq 'org-agenda-files settings)))
         (files-str (downcase (if files-form (format "%S" files-form) "")))
         (type-str (downcase (if (symbolp type) (symbol-name type) ""))))
    (or (string-search "denote" label)
        (string-search "denote" files-str)
        (string-prefix-p "orgx-denote" type-str)
        (and (string-prefix-p "d" key)
             (assq 'org-agenda-files settings)))))

(defun orgx-web-agenda--date-based-entry-p (entry)
  "Return non-nil when agenda command ENTRY is a date-based calendar view."
  (let ((key (car entry))
        (type (when (>= (length entry) 3) (nth 2 entry))))
    (cond
     ((< (length entry) 3) (equal key "a"))
     ((memq type '(agenda agenda*)) t)
     ((listp type)
      (seq-some (lambda (block)
                  (and (consp block) (memq (car block) '(agenda agenda*))))
                type))
     (t nil))))

(defun orgx-web-agenda--requires-query-p (entry)
  "Return non-nil when agenda command ENTRY is a query-driven view."
  (let ((key (car entry))
        (type (when (>= (length entry) 3) (nth 2 entry))))
    (or (member key '("m" "s"))
        (memq type '(search tags tags-todo)))))

(defun orgx-web-agenda--entry-group (entry)
  "Return group label string for agenda command ENTRY."
  (cond
   ((< (length entry) 3)
    (if (member (car entry) '("m" "s")) "Query" "Built-in"))
   ((orgx-web-agenda--denote-entry-p entry) "Denote")
   ((fboundp 'orgx--agenda-view-group)
    (let ((g (orgx--agenda-view-group entry)))
      (if (and (equal g "File-scoped") (orgx-web-agenda--denote-entry-p entry))
          "Denote"
        g)))
   ((assq 'org-agenda-files (orgx-web-agenda--entry-settings entry))
    "File-scoped")
   ((listp (nth 2 entry)) "Global: Block")
   (t (format "Global: %s" (capitalize (format "%s" (nth 2 entry)))))))

(defun orgx-web-agenda--entry-kind (entry)
  "Return view kind string for agenda command ENTRY."
  (cond
   ((< (length entry) 3) "built-in")
   ((listp (nth 2 entry)) "block")
   (t (format "%s" (nth 2 entry)))))

(defun orgx-web-agenda--valid-entry-p (entry)
  "Return non-nil when ENTRY is a selectable agenda command entry."
  (and (proper-list-p entry)
       (stringp (car entry))
       (not (string-empty-p (car entry)))
       (stringp (cadr entry))))

(defun orgx-web-agenda--raw-entries ()
  "Return active built-in and custom agenda command entries."
  (let* ((builtins (if (and (boundp 'orgx-agenda-builtin-views)
                            (listp orgx-agenda-builtin-views))
                       orgx-agenda-builtin-views
                     orgx-web-agenda--fallback-builtin-views))
         (customs (if (and (boundp 'org-agenda-custom-commands)
                           (listp org-agenda-custom-commands))
                      org-agenda-custom-commands
                    nil))
         (hidden (and (boundp 'orgx-web-agenda-hidden-views)
                      orgx-web-agenda-hidden-views))
         (seen (make-hash-table :test #'equal))
         (out nil))
    (dolist (entry (append builtins customs))
      (when (orgx-web-agenda--valid-entry-p entry)
        (let ((key (car entry)))
          (unless (or (member key hidden)
                      (map-elt seen key))
            (setf (map-elt seen key) t)
            (push entry out)))))
    (nreverse out)))

(defun orgx-web-agenda--parse-history-key (candidate)
  "Extract dispatch key from ACR CANDIDATE string (text before first `:')."
  (when (stringp candidate)
    (let* ((idx (string-search ":" candidate))
           (raw (if idx (substring candidate 0 idx) candidate))
           (trimmed (string-trim raw)))
      (unless (string-empty-p trimmed)
        trimmed))))

(defun orgx-web-agenda--history-stats ()
  "Return hash table mapping view key to (COUNT . EARLIEST-INDEX).
Reads `annotated-completing-read-history' under key `orgx-agenda-view'."
  (let ((stats (make-hash-table :test #'equal)))
    (when (and (boundp 'annotated-completing-read-history)
               (hash-table-p annotated-completing-read-history))
      (let ((history (map-elt annotated-completing-read-history 'orgx-agenda-view))
            (idx 0))
        (dolist (cand history)
          (when-let* ((key (orgx-web-agenda--parse-history-key cand)))
            (let ((cur (map-elt stats key)))
              (if cur
                  (setf (map-elt stats key) (cons (1+ (car cur)) (cdr cur)))
                (setf (map-elt stats key) (cons 1 idx)))))
          (setq idx (1+ idx)))))
    stats))

(defun orgx-web-agenda-default-tabs (&optional raw-entries)
  "Return ordered list of default pinned agenda view keys.
Honors explicit `orgx-web-agenda-default-tabs' when non-nil; otherwise
ranks keys from `annotated-completing-read-history' (`orgx-agenda-view')
by descending frequency, ascending recency index, and catalog order,
filling up to `orgx-web-agenda-default-tab-count' from built-in views."
  (let* ((entries (or raw-entries (orgx-web-agenda--raw-entries)))
         (catalog-keys (seq-map #'car entries))
         (override (and (boundp 'orgx-web-agenda-default-tabs)
                        orgx-web-agenda-default-tabs))
         (count (max 1 (or (and (boundp 'orgx-web-agenda-default-tab-count)
                                orgx-web-agenda-default-tab-count)
                           4))))
    (if override
        (delete-dups
         (seq-filter (lambda (k) (member k catalog-keys)) override))
      (let* ((stats (orgx-web-agenda--history-stats))
             (order (make-hash-table :test #'equal))
             (pos 0))
        (dolist (k catalog-keys)
          (setf (map-elt order k) pos)
          (setq pos (1+ pos)))
        (let* ((ranked-history
                (thread-last catalog-keys
                             (seq-filter (lambda (k) (map-elt stats k)))
                             (seq-sort
                              (lambda (a b)
                                (let ((sa (map-elt stats a))
                                      (sb (map-elt stats b)))
                                  (cond
                                   ((/= (car sa) (car sb)) (> (car sa) (car sb)))
                                   ((/= (cdr sa) (cdr sb)) (< (cdr sa) (cdr sb)))
                                   (t (< (map-elt order a) (map-elt order b)))))))))
               (fallbacks (append (seq-filter (lambda (k) (member k catalog-keys))
                                              '("a" "t" "m" "s"))
                                  catalog-keys))
               (combined (delete-dups (append ranked-history fallbacks))))
          (seq-take combined count))))))

(defun orgx-web-agenda-list-views ()
  "Return list of JSON-encodable agenda view descriptor plists."
  (let* ((entries (orgx-web-agenda--raw-entries))
         (stats (orgx-web-agenda--history-stats))
         (pinned (orgx-web-agenda-default-tabs entries)))
    (seq-map
     (lambda (entry)
       (let* ((key (car entry))
              (settings (orgx-web-agenda--entry-settings entry))
              (stat (map-elt stats key)))
         (list :key key
               :label (cadr entry)
               :group (orgx-web-agenda--entry-group entry)
               :kind (orgx-web-agenda--entry-kind entry)
               :annotation (or (orgx-web-agenda--entry-annotation entry) "")
               :hasCustomFiles (if (assq 'org-agenda-files settings) t :false)
               :isDateBased (if (orgx-web-agenda--date-based-entry-p entry) t :false)
               :requiresQuery (if (orgx-web-agenda--requires-query-p entry) t :false)
               :usageCount (if stat (car stat) 0)
               :pinned (if (member key pinned) t :false))))
     entries)))

(defun orgx-web-agenda-find-view (key)
  "Return view descriptor plist for KEY, or nil when not found."
  (seq-find (lambda (v) (equal (plist-get v :key) key))
            (orgx-web-agenda-list-views)))

(defun orgx-web-agenda-default-view-key (&optional views default-tabs)
  "Return the default active view key for VIEWS and DEFAULT-TABS."
  (let* ((catalog (or views (orgx-web-agenda-list-views)))
         (keys (seq-map (lambda (v) (plist-get v :key)) catalog))
         (configured (and (boundp 'orgx-web-agenda-default-view)
                          orgx-web-agenda-default-view))
         (tabs (or default-tabs (orgx-web-agenda-default-tabs))))
    (cond
     ((and (stringp configured) (member configured keys)) configured)
     ((and tabs (member (car tabs) keys)) (car tabs))
     ((member "a" keys) "a")
     (t (or (car keys) "a")))))

(defun orgx-web-agenda-views-payload ()
  "Return JSON-encodable catalog payload for `/api/views'."
  (let* ((views (orgx-web-agenda-list-views))
         (tabs (orgx-web-agenda-default-tabs))
         (default-key (orgx-web-agenda-default-view-key views tabs)))
    (list :views (vconcat views)
          :defaultTabs (vconcat tabs)
          :defaultView default-key)))

(defun orgx-web-agenda--validate-span (span)
  "Validate and normalize SPAN string (default \"week\")."
  (let ((s (downcase (string-trim (or span "")))))
    (cond
     ((string-empty-p s) "week")
     ((member s orgx-web-agenda--valid-spans) s)
     (t (user-error "Invalid span %S (expected day, week, fortnight, or month)" span)))))

(defun orgx-web-agenda--validate-date (date)
  "Validate and normalize DATE string as `YYYY-MM-DD' (default today)."
  (let ((d (string-trim (or date ""))))
    (cond
     ((string-empty-p d) (format-time-string "%Y-%m-%d"))
     ((string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\'" d) d)
     (t (user-error "Invalid date %S (expected YYYY-MM-DD)" date)))))

(defun orgx-web-agenda--abs-to-iso (abs-day)
  "Convert calendar absolute day integer ABS-DAY to `YYYY-MM-DD'."
  (when (integerp abs-day)
    (pcase-let ((`(,m ,d ,y) (calendar-gregorian-from-absolute abs-day)))
      (format "%04d-%02d-%02d" y m d))))

(defun orgx-web-agenda--date-prop-to-iso (date-prop)
  "Convert Org agenda `date' text property DATE-PROP to `YYYY-MM-DD'."
  (cond
   ((and (listp date-prop) (= (length date-prop) 3)
         (seq-every-p #'integerp date-prop))
    (format "%04d-%02d-%02d" (nth 2 date-prop) (nth 0 date-prop) (nth 1 date-prop)))
   ((integerp date-prop)
    (orgx-web-agenda--abs-to-iso date-prop))
   ((stringp date-prop)
    (if (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}\\'" date-prop)
        date-prop
      ""))
   (t "")))

(defun orgx-web-agenda--collect-agenda-files (settings)
  "Return plist (:files LIST :warnings LIST) for view SETTINGS."
  (let* ((cell (assq 'org-agenda-files settings))
         (raw (cond
               (cell (let ((val (cadr cell)))
                       (if (or (symbolp val) (consp val))
                           (condition-case err
                               (eval val t)
                             (error (list :__eval-error (error-message-string err))))
                         val)))
               ((and (boundp 'org-agenda-files) (listp org-agenda-files))
                org-agenda-files)
               ((and (boundp 'org-agenda-files) (stringp org-agenda-files))
                (list org-agenda-files))
               (t nil)))
         (warnings nil)
         (valid nil))
    (if (and (consp raw) (eq (car raw) :__eval-error))
        (list :files nil :warnings (list (format "Failed to evaluate org-agenda-files: %s" (cadr raw))))
      (dolist (entry (if (listp raw) raw (list raw)))
        (when (and (stringp entry) (not (string-empty-p entry)))
          (let ((path (expand-file-name entry)))
            (cond
             ((not (file-exists-p path))
              (push (format "Missing agenda file: %s" entry) warnings))
             ((not (file-readable-p path))
              (push (format "Unreadable agenda file: %s" entry) warnings))
             ((file-directory-p path)
              (dolist (child (directory-files path t "\\.org\\'" t))
                (if (file-readable-p child)
                    (push child valid)
                  (push (format "Unreadable agenda file: %s" child) warnings))))
             (t
              (push path valid))))))
      (list :files (delete-dups (nreverse valid))
            :warnings (nreverse warnings)))))

(defun orgx-web-agenda--files-signature (files)
  "Return cache-key signature for readable agenda FILES."
  (seq-map
   (lambda (f)
     (let* ((attrs (file-attributes f))
            (live (get-file-buffer f)))
       (list f
             (and attrs (file-attribute-modification-time attrs))
             (and attrs (file-attribute-size attrs))
             (and live (buffer-modified-p live) (buffer-chars-modified-tick live)))))
   files))

(defun orgx-web-agenda--extract-marker-meta (marker)
  "Extract Org heading metadata plist from MARKER safely."
  (if (not (and (markerp marker) (marker-buffer marker) (buffer-live-p (marker-buffer marker))))
      nil
    (condition-case nil
        (with-current-buffer (marker-buffer marker)
          (save-excursion
            (org-with-wide-buffer
             (goto-char marker)
             (let* ((file (or buffer-file-name ""))
                    (pos (point))
                    (hl-path (mapconcat #'identity (org-get-outline-path t) "/"))
                    (org-id (or (org-entry-get nil "ID") ""))
                    (custom-id (or (org-entry-get nil "CUSTOM_ID") ""))
                    (sched (or (org-entry-get nil "SCHEDULED") ""))
                    (dead (or (org-entry-get nil "DEADLINE") ""))
                    (prio (let ((p (org-entry-get nil "PRIORITY")))
                            (or p "")))
                    (todo (or (org-get-todo-state) ""))
                    (todo-type (cond
                                ((string-empty-p todo) "")
                                ((member todo org-done-keywords) "done")
                                (t "todo")))
                    (title (or (org-get-heading t t t t) ""))
                    (has-body (save-excursion
                                (org-end-of-meta-data t)
                                (let ((end (save-excursion (org-entry-end-position))))
                                  (and (< (point) end)
                                       (not (string-empty-p
                                             (string-trim
                                              (buffer-substring-no-properties (point) end)))))))))
               (list :file file
                     :fileName (if (string-empty-p file) "" (file-name-nondirectory file))
                     :pos pos
                     :headlinePath hl-path
                     :orgId org-id
                     :customId custom-id
                     :scheduled sched
                     :deadline dead
                     :priority prio
                     :todo todo
                     :todoType todo-type
                     :title title
                     :hasBody (if has-body t :false))))))
      (error nil))))

(defun orgx-web-agenda--line-item (line-start line-end)
  "Parse an agenda item from current buffer between LINE-START and LINE-END."
  (let* ((hd-marker (get-text-property line-start 'org-hd-marker))
         (marker (or hd-marker (get-text-property line-start 'org-marker)))
         (meta (and marker (orgx-web-agenda--extract-marker-meta marker)))
         (raw-text (string-trim (buffer-substring-no-properties line-start line-end)))
         (txt-prop (get-text-property line-start 'txt))
         (todo (or (plist-get meta :todo)
                   (get-text-property line-start 'todo-state)
                   ""))
         (todo-type (or (plist-get meta :todoType)
                        (if (string-empty-p todo) "" "todo")))
         (title (or (and (plist-get meta :title)
                         (not (string-empty-p (plist-get meta :title)))
                         (plist-get meta :title))
                    (and (stringp txt-prop) (substring-no-properties txt-prop))
                    raw-text))
         (file (or (plist-get meta :file) ""))
         (pos (or (plist-get meta :pos) 0))
         (org-id (or (plist-get meta :orgId) ""))
         (custom-id (or (plist-get meta :customId) ""))
         (id (cond
              ((not (string-empty-p org-id)) org-id)
              ((not (string-empty-p custom-id)) custom-id)
              ((not (string-empty-p file)) (format "%s:%d" file pos))
              (t (format "line:%d" line-start))))
         (tags-raw (get-text-property line-start 'tags))
         (tags (if (listp tags-raw)
                   (vconcat (seq-map #'substring-no-properties tags-raw))
                 []))
         (prio (or (and (plist-get meta :priority)
                        (not (string-empty-p (plist-get meta :priority)))
                        (plist-get meta :priority))
                   ""))
         (date-iso (orgx-web-agenda--date-prop-to-iso
                    (or (get-text-property line-start 'date)
                        (get-text-property line-start 'day))))
         (time-str (or (get-text-property line-start 'time) ""))
         (tod (get-text-property line-start 'time-of-day))
         (item-type (or (get-text-property line-start 'type) ""))
         (extra (or (get-text-property line-start 'extra) ""))
         (category (or (get-text-property line-start 'org-category) "")))
    (list :id id
          :file file
          :fileName (or (plist-get meta :fileName) "")
          :pos pos
          :headlinePath (or (plist-get meta :headlinePath) title)
          :orgId org-id
          :customId custom-id
          :title (string-trim title)
          :rawText raw-text
          :todo todo
          :todoType todo-type
          :priority prio
          :category (if (stringp category) (substring-no-properties category) "")
          :tags tags
          :date date-iso
          :time (if (stringp time-str) (string-trim (substring-no-properties time-str)) "")
          :timeOfDay (if (integerp tod) tod -1)
          :type (if (stringp item-type) (substring-no-properties item-type) "")
          :extra (if (stringp extra) (string-trim (substring-no-properties extra)) "")
          :scheduled (or (plist-get meta :scheduled) "")
          :deadline (or (plist-get meta :deadline) "")
          :hasBody (or (plist-get meta :hasBody) :false))))

(defun orgx-web-agenda--parse-buffer (buffer today-iso default-title)
  "Parse agenda BUFFER text properties into a list of section plists.
TODAY-ISO is `YYYY-MM-DD' for computing `:isToday'."
  (let ((sections nil)
        (current nil)
        (todo-keywords nil))
    (with-current-buffer buffer
      (save-excursion
        (goto-char (point-min))
        (while (not (eobp))
          (let* ((ls (line-beginning-position))
                 (le (line-end-position))
                 (line (string-trim (buffer-substring-no-properties ls le)))
                 (is-struct (get-text-property ls 'org-agenda-structural-header))
                 (is-date (get-text-property ls 'org-agenda-date-header))
                 (has-marker (or (get-text-property ls 'org-marker)
                                 (get-text-property ls 'org-hd-marker))))
            (cond
             ((and is-struct (not (string-empty-p line)))
              (when current (push current sections))
              (setq current (list :title line :kind "block" :date ""
                                  :isToday :false :items nil)))
             ((and is-date (not (string-empty-p line)))
              (when current (push current sections))
              (let ((d (orgx-web-agenda--date-prop-to-iso
                        (get-text-property ls 'day))))
                (setq current (list :title line :kind "date" :date d
                                    :isToday (if (equal d today-iso) t :false)
                                    :items nil))))
             (has-marker
              (unless current
                (setq current (list :title default-title :kind "header" :date ""
                                    :isToday :false :items nil)))
              (let ((item (orgx-web-agenda--line-item ls le)))
                (unless (string-empty-p (plist-get item :todo))
                  (cl-pushnew (plist-get item :todo) todo-keywords :test #'equal))
                (setq current (plist-put current :items
                                         (cons item (plist-get current :items))))))))
          (forward-line 1))))
    (when current (push current sections))
    (let ((final-sections
           (seq-map
            (lambda (sec)
              (let ((items (nreverse (plist-get sec :items))))
                (list :title (plist-get sec :title)
                      :kind (plist-get sec :kind)
                      :date (plist-get sec :date)
                      :isToday (plist-get sec :isToday)
                      :count (length items)
                      :items (vconcat items))))
            (nreverse sections))))
      (list :sections (vconcat final-sections)
            :totalCount (apply #'+ (seq-map (lambda (s) (plist-get s :count)) final-sections))
            :todoKeywords (vconcat (nreverse todo-keywords))))))

(defun orgx-web-agenda--filter-sections-by-query (sections query)
  "Filter SECTIONS items case-insensitively by QUERY substring."
  (let ((needle (downcase (string-trim (or query "")))))
    (if (string-empty-p needle)
        sections
      (let ((filtered nil))
        (dolist (sec (append sections nil))
          (let ((items (seq-filter
                        (lambda (item)
                          (let ((hay (downcase
                                      (string-join
                                       (list (or (plist-get item :title) "")
                                             (or (plist-get item :todo) "")
                                             (or (plist-get item :category) "")
                                             (string-join (append (plist-get item :tags) nil) " ")
                                             (or (plist-get item :fileName) ""))
                                       " "))))
                            (string-search needle hay)))
                        (append (plist-get sec :items) nil))))
            (when items
              (push (list :title (plist-get sec :title)
                          :kind (plist-get sec :kind)
                          :date (plist-get sec :date)
                          :isToday (plist-get sec :isToday)
                          :count (length items)
                          :items (vconcat items))
                    filtered))))
        (vconcat (nreverse filtered))))))

(defun orgx-web-agenda--cache-put (cache-key value)
  "Insert VALUE into bounded agenda cache under CACHE-KEY."
  (let ((limit (max 1 (or (and (boundp 'orgx-web-agenda-cache-max-entries)
                               orgx-web-agenda-cache-max-entries)
                          32))))
    (when (and (>= (map-length orgx-web-agenda--cache) limit)
               (not (map-elt orgx-web-agenda--cache cache-key)))
      (clrhash orgx-web-agenda--cache))
    (setf (map-elt orgx-web-agenda--cache cache-key) value)))

(defun orgx-web-agenda--empty-query-snapshot (view norm-span norm-date hint)
  "Return an immediate empty snapshot for query VIEW with HINT text."
  (list :view view
        :generatedAt (format-time-string "%Y-%m-%dT%H:%M:%S%z")
        :span norm-span
        :startDate norm-date
        :query ""
        :totalCount 0
        :sections []
        :todoKeywords []
        :hint hint
        :denotePrefix (orgx-web-paths-app-prefix 'denote)
        :capturePrefix (orgx-web-paths-app-prefix 'orgx-web)
        :warnings []))

(defun orgx-web-agenda--execute-view (key view files norm-span norm-date norm-query warnings)
  "Run agenda view KEY over FILES non-interactively and return snapshot plist."
  (let* ((buf-name (format " *orgx-web-agenda-%d*"
                           (cl-incf orgx-web-agenda--buf-seq)))
         (win-config (unless noninteractive
                       (current-window-configuration)))
         (today-iso (format-time-string "%Y-%m-%d"))
         (span-sym (intern norm-span))
         (parsed nil)
         (cancelled nil))
    (unwind-protect
        (let ((org-agenda-buffer-name buf-name)
              (org-agenda-buffer-tmp-name buf-name)
              (org-agenda-sticky nil)
              (org-agenda-window-setup 'nope)
              (org-agenda-inhibit-startup t)
              (org-agenda-skip-unavailable-files t)
              (org-agenda-span span-sym)
              (org-agenda-start-day norm-date)
              (org-agenda-files files)
              (inhibit-message t)
              (noninteractive t))
          (save-current-buffer
            (cl-letf (((symbol-function 'display-buffer)
                       (lambda (&rest _) nil))
                      ((symbol-function 'pop-to-buffer)
                       (lambda (buffer &rest _)
                         (set-buffer (get-buffer-create buffer))))
                      ((symbol-function 'switch-to-buffer-other-window)
                       (lambda (buffer &rest _)
                         (set-buffer (get-buffer-create buffer))))
                      ((symbol-function 'delete-other-windows)
                       (lambda (&rest _) nil))
                      ((symbol-function 'read-string)
                       (lambda (prompt &rest _)
                         (user-error "Interactive prompt suppressed in web agenda: %s"
                                     prompt)))
                      ((symbol-function 'completing-read)
                       (lambda (prompt &rest _)
                         (user-error "Interactive prompt suppressed in web agenda: %s"
                                     prompt)))
                      ((symbol-function 'read-from-minibuffer)
                       (lambda (prompt &rest _)
                         (user-error "Interactive prompt suppressed in web agenda: %s"
                                     prompt))))
              (unless (with-local-quit
                        (condition-case err
                            (cond
                             ((equal key "s")
                              (org-search-view nil norm-query))
                             ((equal key "m")
                              (if (string-empty-p norm-query)
                                  (org-tags-view nil "+TODO={.}")
                                (org-tags-view nil norm-query)))
                             (t
                              (org-agenda nil key)))
                          (error
                           (push (format "Agenda error: %s" (error-message-string err))
                                 warnings)))
                        t)
                (setq cancelled t))))
          (when (not cancelled)
            (let ((agenda-buf (get-buffer buf-name)))
              (if (buffer-live-p agenda-buf)
                  (setq parsed (orgx-web-agenda--parse-buffer
                                agenda-buf today-iso (plist-get view :label)))
                (setq parsed (list :sections [] :totalCount 0 :todoKeywords []))))))
      (when-let* ((b (get-buffer buf-name)))
        (kill-buffer b))
      (when win-config
        (ignore-errors (set-window-configuration win-config))))
    (if cancelled
        (list :__cancelled t :error "Agenda load cancelled in Emacs.")
      (let* ((sections (if (member key '("s" "m"))
                           (plist-get parsed :sections)
                         (orgx-web-agenda--filter-sections-by-query
                          (plist-get parsed :sections) norm-query)))
             (total (apply #'+ (seq-map (lambda (s) (plist-get s :count))
                                        (append sections nil)))))
        (list :view view
              :generatedAt (format-time-string "%Y-%m-%dT%H:%M:%S%z")
              :span norm-span
              :startDate norm-date
              :query norm-query
              :totalCount total
              :sections sections
              :todoKeywords (plist-get parsed :todoKeywords)
              :denotePrefix (orgx-web-paths-app-prefix 'denote)
              :capturePrefix (orgx-web-paths-app-prefix 'orgx-web)
              :warnings (vconcat (nreverse warnings)))))))

(cl-defun orgx-web-agenda-render-view (key &key span date query)
  "Execute agenda view KEY headlessly and return a JSON-encodable snapshot.
Optional SPAN (`day', `week', `fortnight', `month'), DATE (`YYYY-MM-DD'),
and QUERY filter the output without touching live Emacs windows or
sticky `*Org Agenda*' buffers."
  (let* ((view (orgx-web-agenda-find-view key)))
    (unless view
      (signal 'orgx-web-agenda-not-found (list key)))
    (let* ((norm-span (orgx-web-agenda--validate-span span))
           (norm-date (orgx-web-agenda--validate-date date))
           (norm-query (string-trim (or query ""))))
      (if (and (equal key "s") (string-empty-p norm-query))
          (orgx-web-agenda--empty-query-snapshot
           view norm-span norm-date
           "Enter a search query (press /) to search agenda entries.")
        (let* ((entry (seq-find (lambda (e) (equal (car e) key))
                                (orgx-web-agenda--raw-entries)))
               (settings (orgx-web-agenda--entry-settings entry))
               (collected (orgx-web-agenda--collect-agenda-files settings))
               (files (plist-get collected :files))
               (warnings (plist-get collected :warnings))
               (files-sig (orgx-web-agenda--files-signature files))
               (cache-key (list key norm-span norm-date norm-query files-sig))
               (cached (map-elt orgx-web-agenda--cache cache-key)))
          (if cached
              cached
            (let ((snapshot (orgx-web-agenda--execute-view
                             key view files norm-span norm-date norm-query warnings)))
              (if (plist-get snapshot :__cancelled)
                  (signal 'quit nil)
                (orgx-web-agenda--cache-put cache-key snapshot)
                snapshot))))))))

(defun orgx-web-agenda-async-strategy ()
  "Return effective async strategy symbol: `sync', `timer', or `subprocess'."
  (pcase orgx-web-agenda-async-mode
    ('auto (if noninteractive 'sync 'subprocess))
    ('subprocess 'subprocess)
    ('timer 'timer)
    (_ 'sync)))

(cl-defun orgx-web-agenda-cached-view (key &key span date query)
  "Return cached snapshot for KEY with SPAN, DATE, QUERY, or nil."
  (when-let* ((view (orgx-web-agenda-find-view key)))
    (let* ((norm-span (orgx-web-agenda--validate-span span))
           (norm-date (orgx-web-agenda--validate-date date))
           (norm-query (string-trim (or query ""))))
      (if (and (equal key "s") (string-empty-p norm-query))
          (orgx-web-agenda--empty-query-snapshot
           view norm-span norm-date
           "Enter a search query (press /) to search agenda entries.")
        (let* ((entry (seq-find (lambda (e) (equal (car e) key))
                                (orgx-web-agenda--raw-entries)))
               (settings (orgx-web-agenda--entry-settings entry))
               (collected (orgx-web-agenda--collect-agenda-files settings))
               (files (plist-get collected :files))
               (files-sig (orgx-web-agenda--files-signature files))
               (cache-key (list key norm-span norm-date norm-query files-sig)))
          (map-elt orgx-web-agenda--cache cache-key))))))

(defun orgx-web-agenda--serializable-p (object)
  "Return non-nil when OBJECT can round-trip through `read-from-string'."
  (condition-case nil
      (let ((print-level nil)
            (print-length nil)
            (print-circle t))
        (consp (read-from-string (prin1-to-string object))))
    (error nil)))

(defun orgx-web-agenda--finish-job (job result)
  "Complete JOB with RESULT plist, clean up resources, and notify waiters."
  (unless (plist-get job :done)
    (setf (plist-get job :done) t)
    (when-let* ((timer (plist-get job :timer)))
      (ignore-errors (cancel-timer timer)))
    (let ((job-id (plist-get job :id))
          (cache-key (plist-get job :cache-key)))
      (map-delete orgx-web-agenda--jobs job-id)
      (when (equal (map-elt orgx-web-agenda--jobs-by-key cache-key) job-id)
        (map-delete orgx-web-agenda--jobs-by-key cache-key)))
    (dolist (f (plist-get job :temp-files))
      (when (and (stringp f) (file-exists-p f))
        (ignore-errors (delete-file f))))
    (when (eq (plist-get result :status) 'ok)
      (orgx-web-agenda--cache-put (plist-get job :cache-key)
                                  (plist-get result :snapshot)))
    (dolist (cb (nreverse (plist-get job :callbacks)))
      (condition-case err
          (funcall cb result)
        (error
         (logx-error :cat 'orgx-web-agenda
                     :msg "Agenda job callback failed"
                     :job-id (plist-get job :id)
                     :error (error-message-string err)))))))

(defun orgx-web-agenda-cancel-job (job-id &optional reason)
  "Cancel active background agenda job JOB-ID with optional REASON.
Return non-nil when a running job was cancelled."
  (when-let* ((job (map-elt orgx-web-agenda--jobs job-id)))
    (setf (plist-get job :cancelled) t)
    (when-let* ((proc (plist-get job :process)))
      (when (process-live-p proc)
        (ignore-errors (delete-process proc))))
    (orgx-web-agenda--finish-job
     job (list :status 'error
               :cancelled t
               :error (or reason "Agenda load cancelled.")))
    t))

(defun orgx-web-agenda--worker-script-contents (spec-file _out-file)
  "Return Elisp worker source reading SPEC-FILE and writing JSON to OUT-FILE."
  (let ((print-escape-newlines t))
    (concat
     ";;; orgx-web-agenda background worker -*- lexical-binding: t; -*-\n"
     "(require 'json)\n"
     (format "(let* ((spec (with-temp-buffer (insert-file-contents %S) (read (current-buffer))))\n" spec-file)
     "       (lp (plist-get spec :load-path))\n"
     "       (out-file (plist-get spec :out-file)))\n"
     "  (dolist (dir lp) (when (stringp dir) (add-to-list 'load-path dir)))\n"
     "  (require 'package)\n"
     "  (package-initialize)\n"
     "  (require 'org)\n"
     "  (require 'org-agenda)\n"
     "  (require 'orgx-web-agenda-model)\n"
     "  (when (plist-get spec :load-orgx-denote)\n"
     "    (require 'orgx-denote))\n"
     "  (let ((org-todo-keywords (plist-get spec :todo-keywords))\n"
     "        (denote-directory (or (plist-get spec :denote-directory) (and (boundp 'denote-directory) denote-directory)))\n"
     "        (org-agenda-custom-commands (when (plist-get spec :entry) (list (plist-get spec :entry))))\n"
     "        (org-agenda-files (plist-get spec :files)))\n"
     "    (let ((snapshot (orgx-web-agenda--execute-view\n"
     "                     (plist-get spec :key)\n"
     "                     (plist-get spec :view)\n"
     "                     (plist-get spec :files)\n"
     "                     (plist-get spec :span)\n"
     "                     (plist-get spec :date)\n"
     "                     (plist-get spec :query)\n"
     "                     (plist-get spec :warnings))))\n"
     "      (with-temp-file out-file\n"
     "        (insert (json-encode snapshot))))))\n")))

(defun orgx-web-agenda--run-subprocess-job (job key view entry files norm-span norm-date norm-query warnings)
  "Spawn a background Emacs worker process for JOB."
  (let* ((spec-file (make-temp-file "oa-spec-" nil ".el"))
         (script-file (make-temp-file "oa-worker-" nil ".el"))
         (out-file (make-temp-file "oa-out-" nil ".json"))
         (emacs-bin (expand-file-name invocation-name invocation-directory))
         (timeout (max 1 (or orgx-web-agenda-timeout-seconds 60)))
         (spec (list :key key
                     :view view
                     :entry (when (>= (length entry) 3) entry)
                     :files files
                     :span norm-span
                     :date norm-date
                     :query norm-query
                     :warnings warnings
                     :todo-keywords (and (boundp 'org-todo-keywords) org-todo-keywords)
                     :load-orgx-denote (if (featurep 'orgx-denote) t nil)
                     :denote-directory (and (boundp 'denote-directory)
                                            (stringp denote-directory)
                                            denote-directory)
                     :load-path (seq-filter #'stringp load-path)
                     :out-file out-file)))
    (setf (plist-get job :temp-files) (list spec-file script-file out-file))
    (set-file-modes spec-file #o600)
    (set-file-modes script-file #o600)
    (set-file-modes out-file #o600)
    (with-temp-file spec-file
      (let ((print-level nil) (print-length nil) (print-circle t))
        (prin1 spec (current-buffer))))
    (with-temp-file script-file
      (insert (orgx-web-agenda--worker-script-contents spec-file out-file)))
    (let* ((err-buf (generate-new-buffer " *oa-worker-err*"))
           (proc
            (make-process
             :name (format "orgx-agenda-%s" (plist-get job :id))
             :buffer err-buf
             :noquery t
             :connection-type 'pipe
             :command (list emacs-bin "-Q" "--batch" "-l" script-file)
             :sentinel
             (lambda (p _event)
               (when (memq (process-status p) '(exit signal))
                 (unwind-protect
                     (cond
                      ((plist-get job :done) nil)
                      ((plist-get job :cancelled)
                       (orgx-web-agenda--finish-job
                        job (list :status 'error :cancelled t
                                  :error "Agenda load cancelled.")))
                      ((/= (process-exit-status p) 0)
                       (let ((msg (with-current-buffer err-buf
                                    (string-trim (buffer-string)))))
                         (orgx-web-agenda--finish-job
                          job (list :status 'error
                                    :error (if (string-empty-p msg)
                                               "Background agenda worker failed."
                                             (format "Agenda worker failed: %s"
                                                     (car (split-string msg "\n" t))))))))
                      ((and (file-exists-p out-file)
                            (> (file-attribute-size (file-attributes out-file)) 0))
                       (condition-case err
                           (let ((snap (json-parse-string
                                        (with-temp-buffer
                                          (insert-file-contents out-file)
                                          (buffer-string))
                                        :object-type 'plist
                                        :array-type 'array
                                        :null-object nil
                                        :false-object :false)))
                             (if (plist-get snap :__cancelled)
                                 (orgx-web-agenda--finish-job
                                  job (list :status 'error :cancelled t
                                            :error (or (plist-get snap :error)
                                                       "Agenda load cancelled.")))
                               (orgx-web-agenda--finish-job
                                job (list :status 'ok :snapshot snap))))
                         (error
                          (orgx-web-agenda--finish-job
                           job (list :status 'error
                                     :error (format "Failed to decode agenda result: %s"
                                                    (error-message-string err)))))))
                      (t
                       (orgx-web-agenda--finish-job
                        job (list :status 'error
                                  :error "Background agenda worker produced no output."))))
                   (when (buffer-live-p err-buf)
                     (kill-buffer err-buf))))))))
      (setf (plist-get job :process) proc)
      (setf (plist-get job :timer)
            (run-with-timer
             timeout nil
             (lambda ()
               (orgx-web-agenda-cancel-job
                (plist-get job :id)
                (format "Agenda load timed out after %ds and was cancelled." timeout))))))))

(cl-defun orgx-web-agenda-render-view-async (key callback &key span date query job-id)
  "Render agenda view KEY asynchronously and invoke CALLBACK with result plist.
Result plist has `:status' (`ok' or `error'), `:snapshot' on success,
or `:error' and optional `:cancelled' on failure.  Returns the active
job ID string when queued, or nil when completed synchronously."
  (let* ((view (orgx-web-agenda-find-view key)))
    (unless view
      (funcall callback (list :status 'error :not-found t
                              :error (format "Unknown agenda view: %s" key)))
      (cl-return-from orgx-web-agenda-render-view-async nil))
    (condition-case err
        (let* ((norm-span (orgx-web-agenda--validate-span span))
               (norm-date (orgx-web-agenda--validate-date date))
               (norm-query (string-trim (or query ""))))
          (when (and (equal key "s") (string-empty-p norm-query))
            (funcall callback
                     (list :status 'ok
                           :snapshot (orgx-web-agenda--empty-query-snapshot
                                      view norm-span norm-date
                                      "Enter a search query (press /) to search agenda entries.")))
            (cl-return-from orgx-web-agenda-render-view-async nil))
          (let* ((entry (seq-find (lambda (e) (equal (car e) key))
                                  (orgx-web-agenda--raw-entries)))
                 (settings (orgx-web-agenda--entry-settings entry))
                 (collected (orgx-web-agenda--collect-agenda-files settings))
                 (files (plist-get collected :files))
                 (warnings (plist-get collected :warnings))
                 (files-sig (orgx-web-agenda--files-signature files))
                 (cache-key (list key norm-span norm-date norm-query files-sig))
                 (cached (map-elt orgx-web-agenda--cache cache-key))
                 (strategy (orgx-web-agenda-async-strategy)))
            (when cached
              (funcall callback (list :status 'ok :snapshot cached))
              (cl-return-from orgx-web-agenda-render-view-async nil))
            (when (eq strategy 'sync)
              (let ((snap (orgx-web-agenda--execute-view
                           key view files norm-span norm-date norm-query warnings)))
                (if (plist-get snap :__cancelled)
                    (funcall callback (list :status 'error :cancelled t
                                            :error (plist-get snap :error)))
                  (orgx-web-agenda--cache-put cache-key snap)
                  (funcall callback (list :status 'ok :snapshot snap))))
              (cl-return-from orgx-web-agenda-render-view-async nil))
            (if-let* ((existing-id (map-elt orgx-web-agenda--jobs-by-key cache-key))
                      (existing (map-elt orgx-web-agenda--jobs existing-id)))
                (progn
                  (push callback (plist-get existing :callbacks))
                  existing-id)
              (let* ((id (if (and (stringp job-id)
                                  (not (string-empty-p job-id))
                                  (string-match-p "\\`[A-Za-z0-9_-]+\\'" job-id))
                             job-id
                           (format "oa-job-%d" (cl-incf orgx-web-agenda--job-seq))))
                     (job (list :id id
                                :cache-key cache-key
                                :callbacks (list callback)
                                :done nil
                                :cancelled nil
                                :process nil
                                :timer nil
                                :temp-files nil))
                     (can-subproc (and (eq strategy 'subprocess)
                                       (orgx-web-agenda--serializable-p entry)
                                       (orgx-web-agenda--serializable-p files)
                                       (orgx-web-agenda--serializable-p
                                        (and (boundp 'org-todo-keywords)
                                             org-todo-keywords)))))
                (setf (map-elt orgx-web-agenda--jobs id) job)
                (setf (map-elt orgx-web-agenda--jobs-by-key cache-key) id)
                (if can-subproc
                    (orgx-web-agenda--run-subprocess-job
                     job key view entry files norm-span norm-date norm-query warnings)
                  (setf (plist-get job :timer)
                        (run-with-timer
                         0 nil
                         (lambda ()
                           (unless (plist-get job :done)
                             (let ((snap (orgx-web-agenda--execute-view
                                          key view files norm-span norm-date
                                          norm-query warnings)))
                               (if (plist-get snap :__cancelled)
                                   (orgx-web-agenda--finish-job
                                    job (list :status 'error :cancelled t
                                              :error (plist-get snap :error)))
                                 (orgx-web-agenda--finish-job
                                  job (list :status 'ok :snapshot snap)))))))))
                id))))
      (user-error
       (funcall callback (list :status 'error :bad-request t
                               :error (error-message-string err)))
       nil))))

(defun orgx-web-agenda--find-heading-in-nodes (nodes id-spec)
  "Recursively locate a task node in NODES matching ID-SPEC plist."
  (let ((target-id (plist-get id-spec :id))
        (org-id (plist-get id-spec :orgId))
        (custom-id (plist-get id-spec :customId))
        (pos (plist-get id-spec :pos))
        (hl-path (plist-get id-spec :headlinePath)))
    (seq-some
     (lambda (node)
       (cond
        ((and target-id (not (string-empty-p target-id))
              (or (equal (plist-get node :id) target-id)
                  (equal (plist-get node :orgId) target-id)
                  (equal (plist-get node :customId) target-id)))
         node)
        ((and org-id (not (string-empty-p org-id))
              (equal (plist-get node :orgId) org-id))
         node)
        ((and custom-id (not (string-empty-p custom-id))
              (equal (plist-get node :customId) custom-id))
         node)
        ((and hl-path (not (string-empty-p hl-path))
              (equal (plist-get node :headlinePath) hl-path))
         node)
        ((and (integerp pos) (> pos 0)
              (equal (plist-get node :pos) pos))
         node)
        (t
         (orgx-web-agenda--find-heading-in-nodes
          (append (plist-get node :children) nil) id-spec))))
     nodes)))

(defun orgx-web-agenda-entry-detail (file id-spec)
  "Return full body and drawers for heading matching ID-SPEC in FILE.
FILE is validated through `orgx-web-paths-validate-org-path'."
  (let* ((safe-file (orgx-web-paths-validate-org-path file))
         (tree (orgx-web-tasks-tree safe-file)))
    (unless tree
      (user-error "Org file not readable: %s" safe-file))
    (let ((node (orgx-web-agenda--find-heading-in-nodes
                 (append (plist-get tree :headings) nil) id-spec)))
      (unless node
        (signal 'orgx-web-agenda-not-found (list (or (plist-get id-spec :id) ""))))
      (list :id (plist-get node :id)
            :file safe-file
            :fileName (file-name-nondirectory safe-file)
            :pos (plist-get node :pos)
            :headlinePath (plist-get node :headlinePath)
            :orgId (plist-get node :orgId)
            :customId (plist-get node :customId)
            :title (plist-get node :title)
            :todo (plist-get node :todo)
            :todoType (plist-get node :todoType)
            :priority (plist-get node :priority)
            :tags (plist-get node :tags)
            :scheduled (plist-get node :scheduled)
            :deadline (plist-get node :deadline)
            :body (plist-get node :body)
            :drawers (plist-get node :drawers)
            :denotePrefix (orgx-web-paths-app-prefix 'denote)
            :capturePrefix (orgx-web-paths-app-prefix 'orgx-web)))))

(define-error 'orgx-web-agenda-not-found "Agenda resource not found" 'user-error)

(provide 'orgx-web-agenda-model)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda-model.el ends here
