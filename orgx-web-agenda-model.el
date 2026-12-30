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

(defun orgx-web-agenda--entry-group (entry)
  "Return group label string for agenda command ENTRY."
  (if (fboundp 'orgx--agenda-view-group)
      (orgx--agenda-view-group entry)
    (cond
     ((< (length entry) 3) "Built-in")
     ((assq 'org-agenda-files (orgx-web-agenda--entry-settings entry))
      "File-scoped")
     ((listp (nth 2 entry)) "Global: Block")
     (t (format "Global: %s" (capitalize (format "%s" (nth 2 entry))))))))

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
         (prio-raw (get-text-property line-start 'priority))
         (prio (or (and (plist-get meta :priority)
                        (not (string-empty-p (plist-get meta :priority)))
                        (plist-get meta :priority))
                   (if (integerp prio-raw) "" "")))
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
           (norm-query (string-trim (or query "")))
           (entry (seq-find (lambda (e) (equal (car e) key))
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
        (let* ((buf-name (format " *orgx-web-agenda-%d*"
                                 (cl-incf orgx-web-agenda--buf-seq)))
               (win-config (unless noninteractive
                             (current-window-configuration)))
               (today-iso (format-time-string "%Y-%m-%d"))
               (span-sym (intern norm-span))
               (parsed nil))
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
                             (lambda (&rest _) nil)))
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
                             warnings)))))
                (let ((agenda-buf (get-buffer buf-name)))
                  (if (buffer-live-p agenda-buf)
                      (setq parsed (orgx-web-agenda--parse-buffer
                                    agenda-buf today-iso (plist-get view :label)))
                    (setq parsed (list :sections [] :totalCount 0 :todoKeywords [])))))
            (when-let* ((b (get-buffer buf-name)))
              (kill-buffer b))
            (when win-config
              (ignore-errors (set-window-configuration win-config))))
          (let* ((sections (if (member key '("s" "m"))
                               (plist-get parsed :sections)
                             (orgx-web-agenda--filter-sections-by-query
                              (plist-get parsed :sections) norm-query)))
                 (total (apply #'+ (seq-map (lambda (s) (plist-get s :count))
                                            (append sections nil))))
                 (snapshot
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
                        :warnings (vconcat (nreverse warnings)))))
            (orgx-web-agenda--cache-put cache-key snapshot)
            snapshot))))))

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
