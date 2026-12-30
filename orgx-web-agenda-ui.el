;;; orgx-web-agenda-ui.el --- Server-rendered mobile-first UI for orgx-agenda -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Pure `webx-view' HTML5 renderer and Modus-tokenized responsive CSS
;; for the read-only Org-Agenda web application.  Works completely
;; without CSS or JavaScript (including EWW) and enhances cleanly on
;; mobile (320px-767px) and desktop (>=768px) viewports.

;;; Code:

(require 'calendar)
(require 'cl-lib)
(require 'json)
(require 'seq)
(require 'subr-x)
(require 'orgx-web-paths)
(require 'webx-css)
(require 'webx-dom)
(require 'webx-view)

(defun orgx-web-agenda-ui-styles ()
  "Return `webx-css' rule list for Orgx Agenda Web."
  '(("html,body"
     (margin . "0") (padding . "0") (min-height . "100dvh")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-family . "var(--font-ui)") (overflow-x . "hidden"))
    ("#oa-app"
     (display . "flex") (flex-direction . "column")
     (min-height . "100dvh") (max-width . "100vw")
     (overflow-x . "hidden")
     (background . "var(--bg-main)") (color . "var(--fg-main)"))
    (".oa-ws-badge"
     (flex . "0 0 auto") (display . "inline-flex") (align-items . "center")
     (gap . "5px") (padding . "3px 9px")
     (font-family . "var(--font-mono)") (font-size . "11px"))
    (".oa-ws-badge::before"
     (content . "''") (width . "6px") (height . "6px")
     (border-radius . "999px") (background . "currentColor"))
    (".oa-ws-badge[data-state=open]"
     (color . "var(--success)") (border-color . "var(--success)")
     (background . "var(--bg-main)"))
    (".oa-ws-badge[data-state=closed],.oa-ws-badge[data-state=error]"
     (color . "var(--danger)") (border-color . "var(--danger)")
     (background . "var(--bg-main)"))
    (".oa-tabs-bar"
     (display . "flex") (align-items . "stretch") (gap . "4px")
     (background . "var(--bg-dim)") (border-bottom . "1px solid var(--border)")
     (padding . "0 8px") (min-width . "0"))
    (".oa-tabs-bar .webx-tab-bar"
     (flex . "1 1 auto") (border-bottom . "0") (padding . "4px 0"))
    (".oa-tabs-actions"
     (display . "flex") (align-items . "center") (gap . "4px")
     (flex . "0 0 auto") (padding . "4px 0"))
    (".oa-filter-form"
     (display . "flex") (flex-wrap . "wrap") (align-items . "flex-end")
     (gap . "8px") (padding . "10px 12px")
     (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)"))
    (".oa-field"
     (display . "flex") (flex-direction . "column") (gap . "3px")
     (min-width . "0"))
    (".oa-field--grow" (flex . "1 1 160px"))
    (".oa-field label"
     (font-size . "11px") (font-weight . "600") (color . "var(--fg-muted)")
     (text-transform . "uppercase") (letter-spacing . "0.04em"))
    (".oa-field input,.oa-field select"
     (min-height . "var(--tap-min, 44px)") (padding . "6px 10px")
     (font-size . "16px") (max-width . "100%"))
    (".oa-main"
     (flex . "1 1 auto") (padding . "12px") (min-width . "0"))
    (".oa-main .webx-workspace-controls"
     (margin-bottom . "10px"))
    (".oa-view-group" (margin-bottom . "14px"))
    (".oa-view-group h3"
     (margin . "0 0 6px 0") (font-size . "12px") (font-weight . "700")
     (color . "var(--fg-muted)") (text-transform . "uppercase")
     (letter-spacing . "0.04em"))
    (".oa-view-list" (list-style . "none") (margin . "0") (padding . "0"))
    (".oa-view-row"
     (display . "flex") (align-items . "center") (gap . "4px")
     (margin-bottom . "2px"))
    (".oa-view-link"
     (flex . "1 1 auto") (min-width . "0") (display . "flex")
     (align-items . "center") (gap . "6px")
     (min-height . "var(--tap-min, 44px)") (padding . "6px 10px")
     (border . "1px solid transparent") (border-radius . "6px")
     (color . "var(--fg-main)") (text-decoration . "none")
     (overflow-wrap . "anywhere"))
    (".oa-view-link:hover"
     (background . "var(--bg-panel)") (border-color . "var(--border)"))
    (".oa-view-link[aria-current=\"page\"]"
     (background . "var(--bg-tint)") (border-color . "var(--accent)")
     (color . "var(--accent)") (font-weight . "600"))
    (".oa-view-key"
     (font-family . "var(--font-mono)") (font-size . "12px")
     (font-weight . "700") (color . "var(--accent)") (flex . "0 0 auto"))
    (".oa-pin-btn"
     (flex . "0 0 auto") (min-width . "var(--tap-min, 44px)")
     (min-height . "var(--tap-min, 44px)") (padding . "0")
     (border . "1px solid transparent") (border-radius . "6px")
     (background . "transparent") (color . "var(--fg-muted)")
     (cursor . "pointer") (font-size . "16px"))
    (".oa-pin-btn[aria-pressed=\"true\"]" (color . "var(--accent)"))
    (".oa-pin-btn:hover"
     (background . "var(--bg-panel)") (border-color . "var(--border)"))
    (".oa-date-bar"
     (display . "flex") (align-items . "center") (justify-content . "space-between")
     (flex-wrap . "wrap") (gap . "8px") (margin-bottom . "10px"))
    (".oa-date-steps"
     (display . "inline-flex") (align-items . "center") (gap . "6px"))
    (".oa-warnings"
     (margin-bottom . "12px") (padding . "10px 12px")
     (border . "1px solid var(--warning)") (border-radius . "6px")
     (background . "var(--bg-dim)") (color . "var(--fg-main)")
     (font-size . "0.9rem"))
    (".oa-warnings ul" (margin . "4px 0 0 18px") (padding . "0"))
    (".oa-quick-filters" (margin-bottom . "12px"))
    (".oa-section"
     (margin-bottom . "16px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius, 8px)") (overflow . "hidden")
     (background . "var(--bg-main)"))
    (".oa-section--today"
     (border-color . "var(--accent)"))
    (".oa-section > .webx-section-header"
     (margin . "0") (padding . "8px 12px")
     (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)"))
    (".oa-section--today > .webx-section-header"
     (background . "var(--bg-tint)"))
    (".oa-items" (list-style . "none") (margin . "0") (padding . "0"))
    (".oa-item"
     (border-bottom . "1px solid var(--border)")
     (padding . "10px 12px") (display . "flex")
     (flex-direction . "column") (gap . "4px"))
    (".oa-item:last-child" (border-bottom . "0"))
    (".oa-item--selected"
     (background . "var(--bg-tint)")
     (box-shadow . "inset 3px 0 0 var(--accent)"))
    (".oa-item-top"
     (display . "flex") (align-items . "baseline") (flex-wrap . "wrap")
     (gap . "6px") (min-width . "0"))
    (".oa-item-title"
     (flex . "1 1 auto") (min-width . "0") (font-size . "1rem")
     (font-weight . "500") (line-height . "1.35")
     (overflow-wrap . "anywhere"))
    (".oa-item-select"
     (background . "transparent") (border . "0") (padding . "0")
     (margin . "0") (color . "inherit") (font . "inherit")
     (text-align . "left") (cursor . "pointer")
     (text-decoration . "none") (overflow-wrap . "anywhere"))
    (".oa-item-select:hover" (text-decoration . "underline"))
    (".oa-item-meta"
     (display . "flex") (align-items . "center") (flex-wrap . "wrap")
     (gap . "6px") (font-size . "0.82rem") (color . "var(--fg-muted)"))
    (".oa-todo-badge"
     (display . "inline-flex") (align-items . "center")
     (padding . "1px 7px") (border-radius . "4px")
     (border . "1px solid var(--border)") (background . "var(--bg-main)")
     (color . "var(--fg-main)") (font-family . "var(--font-mono)")
     (font-size . "11px") (font-weight . "700") (white-space . "nowrap"))
    (".oa-todo-badge[data-todo=DONE],.oa-todo-badge[data-todo=CANCELED],.oa-todo-badge[data-todo=CANCELLED]"
     (color . "var(--success)") (border-color . "var(--success)"))
    (".oa-todo-badge[data-todo=INPROGRESS],.oa-todo-badge[data-todo=NEXT]"
     (color . "var(--accent)") (border-color . "var(--accent)"))
    (".oa-todo-badge[data-todo=WAITING],.oa-todo-badge[data-todo=HOLD],.oa-todo-badge[data-todo=PAUSED]"
     (color . "var(--warning)") (border-color . "var(--warning)"))
    (".oa-todo-badge[data-todo=BLOCKED]"
     (color . "var(--danger)") (border-color . "var(--danger)"))
    (".oa-prio-badge"
     (font-family . "var(--font-mono)") (font-size . "11px")
     (font-weight . "700") (color . "var(--warning)"))
    (".ox-tag"
     (display . "inline-flex") (align-items . "center")
     (font-family . "var(--font-mono)") (font-size . "11px")
     (padding . "1px 6px") (border-radius . "999px")
     (background . "var(--bg-tint)") (color . "var(--accent)")
     (border . "1px solid var(--border)") (white-space . "nowrap"))
    (".ox-tag-group"
     (display . "inline-flex") (align-items . "center") (gap . "4px"))
    (".ox-link-denote" (color . "var(--accent)") (text-decoration . "underline"))
    (".ox-link-file"
     (font-family . "var(--font-mono)") (color . "var(--fg-muted)"))
    (".oa-inspector"
     (padding . "12px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius, 8px)") (background . "var(--bg-panel)"))
    (".oa-inspector h3"
     (margin . "0 0 8px 0") (font-size . "1rem") (font-weight . "700")
     (overflow-wrap . "anywhere"))
    (".oa-inspector-body"
     (font-family . "var(--font-mono)") (font-size . "13px")
     (line-height . "1.55") (white-space . "pre-wrap")
     (overflow-wrap . "anywhere") (margin-top . "8px"))
    (".ox-drawer"
     (padding . "6px 10px") (margin-top . "8px")
     (border . "1px solid var(--border)") (border-radius . "6px")
     (background . "var(--bg-main)") (font-family . "var(--font-mono)")
     (font-size . "12px"))
    (".ox-drawer summary" (cursor . "pointer") (font-weight . "600"))
    (".ox-drawer dl"
     (display . "grid") (grid-template-columns . "max-content minmax(0,1fr)")
     (gap . "4px 10px") (margin . "6px 0 0"))
    (".ox-drawer dt" (color . "var(--fg-muted)"))
    (".ox-drawer dd" (margin . "0") (overflow-wrap . "anywhere"))
    (".oa-mobile-toolbar"
     (position . "sticky") (bottom . "0") (z-index . "20")
     (display . "flex") (align-items . "center") (justify-content . "space-around")
     (gap . "6px")
     (padding . "6px 8px calc(6px + env(safe-area-inset-bottom)) 8px")
     (background . "var(--bg-dim)") (border-top . "1px solid var(--border)"))
    (".oa-mobile-toolbar .webx-btn" (flex . "1 1 0") (min-width . "0"))
    (".oa-cmd-item"
     (display . "flex") (align-items . "center") (gap . "8px")
     (width . "100%") (min-height . "var(--tap-min, 44px)")
     (padding . "6px 10px") (border . "1px solid transparent")
     (border-radius . "6px") (background . "transparent")
     (color . "var(--fg-main)") (text-align . "left") (cursor . "pointer"))
    (".oa-cmd-key"
     (font-family . "var(--font-mono)") (font-size . "12px")
     (font-weight . "700") (color . "var(--accent)"))
    ("@media (max-width: 767px)"
     (".oa-filter-form" (padding . "8px 10px"))
     (".oa-main" (padding . "8px 8px 16px 8px"))
     (".oa-tabs-actions .webx-btn-label"
      (position . "absolute") (width . "1px") (height . "1px")
      (padding . "0") (margin . "-1px") (overflow . "hidden")
      (clip . "rect(0,0,0,0)") (white-space . "nowrap") (border . "0")))
    ("@media (min-width: 768px)"
     (".oa-mobile-toolbar" (display . "none"))
     (".oa-main .webx-workspace-navigation" (flex . "0 0 16rem"))
     (".oa-main .webx-workspace-inspector" (flex . "0 0 20rem")))))

(defun orgx-web-agenda-ui--safe-href (target denote-prefix)
  "Resolve safe href for Org link TARGET with optional DENOTE-PREFIX."
  (let ((raw (string-trim (or target ""))))
    (cond
     ((or (string-empty-p raw)
          (let ((l (downcase raw)))
            (or (string-prefix-p "javascript:" l)
                (string-prefix-p "data:" l)
                (string-prefix-p "vbscript:" l))))
      nil)
     ((or (string-prefix-p "http://" raw)
          (string-prefix-p "https://" raw)
          (string-prefix-p "mailto:" raw)
          (string-prefix-p "/" raw))
      raw)
     ((and (string-prefix-p "denote:" (downcase raw))
           (not (string-empty-p (or denote-prefix ""))))
      (let* ((rest (substring raw 7))
             (parts (split-string rest "::"))
             (id (car parts)))
        (when (and id (not (string-empty-p id)))
          (concat (string-remove-suffix "/" denote-prefix)
                  "/n/" (url-hexify-string id)))))
     (t nil))))

(defun orgx-web-agenda-ui--inline-nodes (text denote-prefix)
  "Convert inline Org links in TEXT into safe `webx-dom' nodes."
  (let ((s (or text ""))
        (pos 0)
        (out nil))
    (while (string-match "\\[\\[\\([^]]+\\)\\]\\(?:\\[\\([^]]*\\)\\]\\)?\\]" s pos)
      (when (> (match-beginning 0) pos)
        (push (substring s pos (match-beginning 0)) out))
      (let* ((target (match-string 1 s))
             (label (or (match-string 2 s) target))
             (href (orgx-web-agenda-ui--safe-href target denote-prefix))
             (is-denote (string-prefix-p "denote:" (downcase target))))
        (if href
            (push `(a ,(delq nil
                             (list (cons 'class (if is-denote "ox-link ox-link-denote" "ox-link"))
                                   (cons 'href href)
                                   (when (or (string-prefix-p "http://" href)
                                             (string-prefix-p "https://" href))
                                     '(rel . "noopener noreferrer"))))
                      ,label)
                  out)
          (push label out)))
      (setq pos (match-end 0)))
    (when (< pos (length s))
      (push (substring s pos) out))
    (or (nreverse out) (list ""))))

(defun orgx-web-agenda-ui--shift-date (iso-date delta-days)
  "Return ISO-DATE shifted by DELTA-DAYS as `YYYY-MM-DD'."
  (if (and (stringp iso-date)
           (string-match "\\`\\([0-9]\\{4\\}\\)-\\([0-9]\\{2\\}\\)-\\([0-9]\\{2\\}\\)\\'" iso-date))
      (let* ((y (string-to-number (match-string 1 iso-date)))
             (m (string-to-number (match-string 2 iso-date)))
             (d (string-to-number (match-string 3 iso-date)))
             (abs (+ (calendar-absolute-from-gregorian (list m d y)) delta-days)))
        (pcase-let ((`(,nm ,nd ,ny) (calendar-gregorian-from-absolute abs)))
          (format "%04d-%02d-%02d" ny nm nd)))
    (format-time-string "%Y-%m-%d")))

(defun orgx-web-agenda-ui--span-days (span)
  "Return day step size corresponding to SPAN string."
  (pcase span
    ("day" 1)
    ("fortnight" 14)
    ("month" 30)
    (_ 7)))

(defun orgx-web-agenda-ui--view-url (base key span date query)
  "Build shareable URL for agenda view KEY under BASE."
  (let* ((params
          (delq nil
                (list (when (and span (not (string-empty-p span)))
                        (concat "span=" (url-hexify-string span)))
                      (when (and date (not (string-empty-p date)))
                        (concat "date=" (url-hexify-string date)))
                      (when (and query (not (string-empty-p query)))
                        (concat "q=" (url-hexify-string query)))))))
    (concat base "/v/" (url-hexify-string key)
            (if params (concat "?" (string-join params "&")) ""))))

(defun orgx-web-agenda-ui--group-views (views)
  "Group VIEWS list preserving order into alist of (GROUP . ITEMS)."
  (let ((groups nil))
    (dolist (v views)
      (let* ((g (or (plist-get v :group) "Other"))
             (cell (assoc g groups)))
        (if cell
            (setcdr cell (append (cdr cell) (list v)))
          (setq groups (append groups (list (cons g (list v))))))))
    groups))

(defun orgx-web-agenda-ui--render-sidebar (base views active-key span date query)
  "Render grouped view navigation sidebar DOM."
  (let ((groups (orgx-web-agenda-ui--group-views views)))
    `(nav ((id . "oa-view-sidebar") (aria-label . "All agenda views"))
          ,@(seq-map
             (lambda (grp)
               `(div ((class . "oa-view-group"))
                     (h3 nil ,(car grp))
                     (ul ((class . "oa-view-list"))
                         ,@(seq-map
                            (lambda (v)
                              (let* ((k (plist-get v :key))
                                     (active (equal k active-key))
                                     (pinned (eq (plist-get v :pinned) t))
                                     (href (orgx-web-agenda-ui--view-url base k span date query)))
                                `(li ((class . "oa-view-row"))
                                     (a ,(delq nil
                                               (list '(class . "oa-view-link")
                                                     (cons 'href href)
                                                     (cons 'data-oa-view-key k)
                                                     (when active '(aria-current . "page"))))
                                        (span ((class . "oa-view-key")) ,k)
                                        (span ((class . "oa-view-label")) ,(plist-get v :label)))
                                     (button ((type . "button")
                                              (class . "oa-pin-btn")
                                              (data-oa-pin . ,k)
                                              (aria-pressed . ,(if pinned "true" "false"))
                                              (aria-label . ,(format "Pin %s" (plist-get v :label)))
                                              (title . "Pin or unpin view tab"))
                                             ,(if pinned "★" "☆")))))
                            (cdr grp)))))
             groups))))

(defun orgx-web-agenda-ui--render-item (item denote-prefix capture-prefix)
  "Render one agenda ITEM `<li>' node."
  (let* ((id (plist-get item :id))
         (file (or (plist-get item :file) ""))
         (file-name (or (plist-get item :fileName) ""))
         (pos (or (plist-get item :pos) 0))
         (hl-path (or (plist-get item :headlinePath) ""))
         (todo (or (plist-get item :todo) ""))
         (prio (or (plist-get item :priority) ""))
         (title (or (plist-get item :title) ""))
         (time-str (or (plist-get item :time) ""))
         (extra (or (plist-get item :extra) ""))
         (cat (or (plist-get item :category) ""))
         (tags (append (plist-get item :tags) nil))
         (capture-href (when (and (not (string-empty-p capture-prefix))
                                  (not (string-empty-p file)))
                         (concat capture-prefix "/?file="
                                 (url-hexify-string file)
                                 (if (string-empty-p hl-path) ""
                                   (concat "&headline=" (url-hexify-string hl-path)))))))
    `(li ((class . "oa-item")
          (data-oa-id . ,id)
          (data-oa-file . ,file)
          (data-oa-pos . ,(format "%s" pos))
          (data-oa-todo . ,todo)
          (data-oa-prio . ,prio)
          (data-oa-type . ,(or (plist-get item :type) "")))
         (div ((class . "oa-item-top"))
              ,@(when (not (string-empty-p todo))
                  `((span ((class . "oa-todo-badge") (data-todo . ,todo)) ,todo)))
              ,@(when (not (string-empty-p prio))
                  `((span ((class . "oa-prio-badge")) ,(format "[#%s]" prio))))
              (span ((class . "oa-item-title"))
                    ,@(orgx-web-agenda-ui--inline-nodes title denote-prefix)))
         (div ((class . "oa-item-meta"))
              ,@(when (not (string-empty-p time-str))
                  `((span ((class . "oa-item-time")) ,time-str)))
              ,@(when (not (string-empty-p extra))
                  `((span ((class . "oa-item-extra")) ,extra)))
              ,@(when (not (string-empty-p cat))
                  `((span ((class . "oa-item-cat")) ,cat)))
              ,@(when (and (string-empty-p cat) (not (string-empty-p file-name)))
                  `((span ((class . "oa-item-file")) ,file-name)))
              ,@(when tags
                  `((span ((class . "ox-tag-group"))
                          ,@(seq-map (lambda (tag)
                                       `(span ((class . "ox-tag"))
                                              ,(format ":%s:" tag)))
                                     tags))))
              ,@(when capture-href
                  `((a ((class . "ox-link-file") (href . ,capture-href))
                       "Capture")))))))

(defun orgx-web-agenda-ui--render-sections (snapshot denote-prefix capture-prefix)
  "Render agenda SNAPSHOT sections or an empty state."
  (let ((sections (append (plist-get snapshot :sections) nil)))
    (if (or (null sections)
            (= (or (plist-get snapshot :totalCount) 0) 0))
        (webx-empty-state
         :title "No matching agenda items"
         :message "Try another view, date, or search filter.")
      `(div ((id . "oa-sections"))
            ,@(seq-map
               (lambda (sec)
                 (let ((is-today (eq (plist-get sec :isToday) t))
                       (items (append (plist-get sec :items) nil)))
                   `(section ((class . ,(if is-today
                                            "oa-section oa-section--today"
                                          "oa-section")))
                             ,(webx-section-header
                               :title (plist-get sec :title)
                               :count (plist-get sec :count)
                               :level 2
                               :subtitle (when is-today "Today"))
                             (ul ((class . "oa-items"))
                                 ,@(seq-map
                                    (lambda (item)
                                      (orgx-web-agenda-ui--render-item
                                       item denote-prefix capture-prefix))
                                    items)))))
               sections)))))

(defun orgx-web-agenda-ui-page (prefix catalog snapshot)
  "Render complete SSR HTML5 page for Orgx Agenda Web mounted at PREFIX.
CATALOG is the plist from `orgx-web-agenda-views-payload' and SNAPSHOT
is the plist from `orgx-web-agenda-render-view'."
  (let* ((base (string-remove-suffix "/" (or prefix "/agenda")))
         (views (append (plist-get catalog :views) nil))
         (default-tabs (append (plist-get catalog :defaultTabs) nil))
         (active-view (plist-get snapshot :view))
         (active-key (or (plist-get active-view :key)
                         (plist-get catalog :defaultView)
                         "a"))
         (span (or (plist-get snapshot :span) "week"))
         (start-date (or (plist-get snapshot :startDate)
                         (format-time-string "%Y-%m-%d")))
         (query (or (plist-get snapshot :query) ""))
         (warnings (append (plist-get snapshot :warnings) nil))
         (denote-prefix (or (plist-get snapshot :denotePrefix)
                            (orgx-web-paths-app-prefix 'denote)))
         (capture-prefix (or (plist-get snapshot :capturePrefix)
                             (orgx-web-paths-app-prefix 'orgx-web)))
         (tab-keys (delete-dups (append default-tabs (list active-key))))
         (tab-items
          (delq nil
                (seq-map
                 (lambda (k)
                   (when-let* ((v (seq-find (lambda (item)
                                              (equal (plist-get item :key) k))
                                            views)))
                     (list :id k
                           :label (plist-get v :label)
                           :href (orgx-web-agenda-ui--view-url base k span start-date query)
                           :active (equal k active-key))))
                 tab-keys)))
         (picker-items
          (seq-map (lambda (v)
                     (let ((k (plist-get v :key)))
                       (list :label (format "%s: %s" k (plist-get v :label))
                             :value k
                             :href (orgx-web-agenda-ui--view-url base k span start-date query)
                             :current (equal k active-key)
                             :description (plist-get v :group))))
                   views))
         (sibling-links
          (delq nil
                (list (when (not (string-empty-p capture-prefix))
                        `(a ((class . "webx-header-link")
                             (href . ,(concat capture-prefix "/"))
                             (title . "Open Capture"))
                            ,@(webx-control-content "c." "Capture")))
                      (when (not (string-empty-p denote-prefix))
                        `(a ((class . "webx-header-link")
                             (href . ,(concat denote-prefix "/"))
                             (title . "Open Denote Notes"))
                            ,@(webx-control-content "▤" "Denote"))))))
         (step (orgx-web-agenda-ui--span-days span))
         (prev-date (orgx-web-agenda-ui--shift-date start-date (- step)))
         (next-date (orgx-web-agenda-ui--shift-date start-date step))
         (today-date (format-time-string "%Y-%m-%d")))
    (webx-dom-render
     (webx-dom-page
      :title (format "Agenda · %s" (or (plist-get active-view :label) active-key))
      :full-bleed t
      :head-extra (webx-view-font-head)
      :styles (list (webx-view-stylesheet) (orgx-web-agenda-ui-styles))
      :scripts (list (concat base "/static/agenda-app.mjs"))
      :body-attrs `((data-oa-prefix . ,base)
                    (data-oa-view . ,active-key)
                    (data-oa-span . ,span)
                    (data-oa-date . ,start-date)
                    (data-oa-query . ,query)
                    (data-oa-default-tabs . ,(json-serialize (vconcat default-tabs)))
                    (data-oa-denote-prefix . ,denote-prefix)
                    (data-oa-capture-prefix . ,capture-prefix))
      :body
      `(div ((id . "oa-app") (data-font . "serif") (data-controls-display . "both"))
            ,(webx-brand-header
              :logo "a."
              :wordmark "agenda"
              :href (concat base "/")
              :controls
              (append
               sibling-links
               `((button ((id . "oa-commander-trigger") (type . "button")
                          (class . "webx-btn webx-btn--secondary")
                          (aria-label . "Jump to agenda view")
                          (title . "Jump to agenda view (v / ⌘K)"))
                         ,@(webx-control-content "⌕" "Views")
                         (kbd ((class . "webx-keyboard-hint")) "v"))
                 (button ((id . "oa-refresh-btn") (type . "button")
                          (class . "webx-btn webx-btn--secondary")
                          (aria-label . "Refresh agenda")
                          (title . "Refresh agenda (r)"))
                         ,@(webx-control-content "↻" "Refresh"))
                 ,(webx-display-menu :id "oa-display" :label "Display" :icon "◐")
                 (span ((id . "oa-ws-badge") (class . "webx-badge oa-ws-badge")
                        (data-state . "connecting")
                        (title . "Live sync status: connecting"))
                       "Read-only"))))
            (div ((class . "oa-tabs-bar"))
                 ,(webx-tab-bar
                   :id "oa-view-tabs"
                   :label "Pinned agenda views"
                   :items tab-items)
                 (div ((class . "oa-tabs-actions"))
                      ,(webx-popup-menu
                        :id "oa-view-picker"
                        :label "All views"
                        :menu-label "All agenda views"
                        :align 'right
                        :items picker-items)))
            (form ((id . "oa-filter-form") (class . "oa-filter-form")
                   (method . "get") (action . ,(concat base "/")))
                  (div ((class . "oa-field"))
                       (label ((for . "oa-view-select")) "View")
                       (select ((id . "oa-view-select") (name . "view"))
                               ,@(seq-map
                                  (lambda (v)
                                    (let ((k (plist-get v :key)))
                                      `(option ,(delq nil
                                                      (list (cons 'value k)
                                                            (when (equal k active-key)
                                                              '(selected . "selected"))))
                                               ,(format "%s: %s" k (plist-get v :label)))))
                                  views)))
                  (div ((class . "oa-field"))
                       (label ((for . "oa-span-select")) "Span")
                       (select ((id . "oa-span-select") (name . "span"))
                               ,@(seq-map
                                  (lambda (s)
                                    `(option ,(delq nil
                                                    (list (cons 'value s)
                                                          (when (equal s span)
                                                            '(selected . "selected"))))
                                             ,(capitalize s)))
                                  '("day" "week" "fortnight" "month"))))
                  (div ((class . "oa-field"))
                       (label ((for . "oa-date-input")) "Date")
                       (input ((id . "oa-date-input") (name . "date")
                               (type . "date") (value . ,start-date))))
                  (div ((class . "oa-field oa-field--grow"))
                       (label ((for . "oa-query-input")) "Filter")
                       (input ((id . "oa-query-input") (name . "q")
                               (type . "search") (value . ,query)
                               (placeholder . "Title, TODO, tag, file..."))))
                  (button ((type . "submit") (class . "webx-btn")) "Apply"))
            (main ((class . "oa-main"))
                  ,(webx-workspace
                    :id "oa-workspace"
                    :navigation-label "Agenda views"
                    :inspector-label "Entry details"
                    :navigation (orgx-web-agenda-ui--render-sidebar
                                 base views active-key span start-date query)
                    :content
                    `(div ((id . "oa-content"))
                          ,@(when warnings
                              `((div ((class . "oa-warnings") (role . "alert"))
                                     (strong nil "Warnings")
                                     (ul nil
                                         ,@(seq-map (lambda (w) `(li nil ,w)) warnings)))))
                          (div ((class . "oa-date-bar"))
                               ,(webx-section-header
                                 :id "oa-active-heading"
                                 :title (or (plist-get active-view :label) active-key)
                                 :count (or (plist-get snapshot :totalCount) 0)
                                 :level 1
                                 :subtitle (or (plist-get active-view :annotation) nil))
                               (div ((class . "oa-date-steps"))
                                    (a ((id . "oa-prev-date") (class . "webx-btn webx-btn--secondary")
                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span prev-date query)))
                                       "‹ Prev")
                                    (a ((id . "oa-today-date") (class . "webx-btn webx-btn--secondary")
                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span today-date query)))
                                       "Today")
                                    (a ((id . "oa-next-date") (class . "webx-btn webx-btn--secondary")
                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span next-date query)))
                                       "Next ›")))
                          (div ((class . "oa-quick-filters"))
                               ,(webx-chip-group
                                 :id "oa-quick-filters"
                                 :label "Quick filters"
                                 :active "all"
                                 :items '((:value "all" :label "All")
                                          (:value "todo" :label "TODO only")
                                          (:value "scheduled" :label "Scheduled")
                                          (:value "deadline" :label "Deadlines")
                                          (:value "priority" :label "Priority A"))))
                          (div ((id . "oa-stream"))
                               ,(orgx-web-agenda-ui--render-sections
                                 snapshot denote-prefix capture-prefix)))
                    :inspector
                    `(aside ((id . "oa-inspector") (class . "oa-inspector")
                             (aria-live . "polite"))
                            (h3 nil "Entry Details")
                            (p ((class . "webx-empty-state-message"))
                               "Select an item to inspect its body and drawers."))))
            (nav ((class . "oa-mobile-toolbar") (aria-label . "Quick agenda actions"))
                 (a ((class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span prev-date query)))
                    "‹")
                 (a ((class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span today-date query)))
                    "Today")
                 (a ((class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span next-date query)))
                    "›")
                 (button ((id . "oa-mobile-views-btn") (type . "button")
                          (class . "webx-btn webx-btn--secondary"))
                         "Views"))
            ,(webx-command-menu
              :id "oa-commander"
              :title "Jump to agenda view..."
              :search-label "Agenda views"))))))

(provide 'orgx-web-agenda-ui)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda-ui.el ends here
