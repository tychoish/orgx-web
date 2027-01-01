;;; orgx-web-agenda-ui.el --- Server-rendered mobile-first UI for orgx-agenda -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Pure `webx-view' HTML5 renderer and Modus-tokenized responsive CSS
;; for the read-only Org-Agenda web application.  Shares the single
;; header, filter popover, wide collapsible sidebar, display menu, and
;; two-pane command palette visual language with `denote-web'.

;;; Code:

(require 'orgx-web-manifest)
(require 'calendar)
(require 'cl-lib)
(require 'json)
(require 'org-element)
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
     ("--oa-sidebar-width" . "340px")
     (display . "flex") (flex-direction . "column")
     (min-height . "100dvh") (max-width . "100vw")
     (overflow-x . "hidden")
     (background . "var(--bg-main)") (color . "var(--fg-main)"))
    (".oa-sidebar-controls"
     (display . "flex") (align-items . "center") (gap . "6px"))
    (".webx-toast-region"
     (position . "fixed") (left . "16px") (right . "auto") (bottom . "16px")
     (z-index . "90") (display . "flex") (flex-direction . "column")
     (gap . "8px") (max-width . "min(400px, calc(100vw - 32px))")
     (pointer-events . "none"))
    ("@keyframes oa-spin"
     ("to" (transform . "rotate(360deg)")))
    (".oa-ws-badge"
     (flex . "0 0 auto") (display . "inline-flex") (align-items . "center")
     (justify-content . "center") (min-width . "82px")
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
    (".oa-ws-badge[data-loading=true]"
     (color . "var(--accent)") (border-color . "var(--accent)")
     (background . "var(--bg-main)"))
    (".oa-ws-badge[data-loading=true]::before"
     (width . "8px") (height . "8px") (background . "transparent")
     (border . "1.5px solid currentColor") (border-top-color . "transparent")
     (animation . "oa-spin 0.8s linear infinite"))
    ("@media (prefers-reduced-motion: reduce)"
     (".oa-ws-badge[data-loading=true]::before" (animation . "none")))
    (".oa-filter-popover"
     (position . "fixed") (top . "56px") (right . "16px")
     (z-index . "50") (width . "min(360px, calc(100vw - 24px))")
     (max-height . "calc(100dvh - 72px)") (overflow-y . "auto")
     (padding . "16px 18px") (background . "var(--bg-main)")
     (border . "1px solid var(--border)") (border-top . "0")
     (border-radius . "0 0 10px 10px")
     (box-shadow . "0 12px 32px rgba(0,0,0,0.16)"))
    ("#oa-app[data-filter-open=false] .oa-filter-popover"
     (display . "none"))
    (".oa-filter-popover h2"
     (margin . "0 0 12px") (font-size . "16px") (font-weight . "600"))
    (".oa-filter-form"
     (display . "flex") (flex-direction . "column") (gap . "12px"))
    (".oa-field"
     (display . "flex") (flex-direction . "column") (gap . "4px")
     (min-width . "0"))
    (".oa-field label"
     (font-size . "12px") (font-weight . "600") (color . "var(--fg-muted)"))
    (".oa-field input,.oa-field select"
     (min-height . "38px") (padding . "6px 10px")
     (font-size . "15px") (width . "100%") (max-width . "100%"))
    (".oa-filter-hint"
     (margin . "0") (font-size . "12px") (color . "var(--fg-muted)"))
    (".oa-filter-actions"
     (display . "flex") (align-items . "center") (gap . "8px"))
    (".oa-main"
     (flex . "1 1 auto") (padding . "12px 16px") (min-width . "0"))
    (".oa-main .webx-workspace-controls" (display . "none"))
    (".oa-view-group" (margin-bottom . "14px"))
    (".oa-view-group h3"
     (margin . "0 0 6px 0") (font-size . "12px") (font-weight . "700")
     (color . "var(--fg-muted)") (text-transform . "uppercase")
     (letter-spacing . "0.04em"))
    (".oa-view-list" (list-style . "none") (margin . "0") (padding . "0"))
    (".oa-view-row"
     (display . "flex") (align-items . "center") (margin-bottom . "2px"))
    (".oa-view-link"
     (flex . "1 1 auto") (min-width . "0") (display . "flex")
     (align-items . "center") (gap . "8px")
     (min-height . "38px") (padding . "6px 10px")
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
    (".oa-date-bar"
     (display . "flex") (align-items . "center") (justify-content . "space-between")
     (flex-wrap . "wrap") (gap . "8px") (margin-bottom . "8px"))
    (".oa-controls-bar"
     (display . "flex") (align-items . "center") (justify-content . "space-between")
     (flex-wrap . "wrap") (gap . "8px 14px") (margin-bottom . "12px"))
    (".oa-date-steps"
     (display . "inline-flex") (align-items . "center") (gap . "4px")
     (flex . "0 0 auto") (padding-inline-start . "12px")
     (border-inline-start . "1px solid var(--border)"))
    (".oa-date-steps .webx-btn"
     (min-height . "36px") (padding . "4px 10px") (font-size . "13px")
     (background . "var(--bg-panel)") (border-color . "var(--border)"))
    (".oa-date-steps .webx-btn:hover:not(:disabled)"
     (background . "var(--bg-tint)") (border-color . "var(--accent)"))
    (".oa-date-steps[hidden]" (display . "none"))
    ("#oa-stream"
     (transition . "opacity 160ms ease"))
    ("#oa-app[data-loading=true] #oa-stream"
     (opacity . "0.55"))
    (".oa-warnings"
     (margin-bottom . "12px") (padding . "10px 12px")
     (border . "1px solid var(--warning)") (border-radius . "6px")
     (background . "var(--bg-dim)") (color . "var(--fg-main)")
     (font-size . "0.9rem"))
    (".oa-warnings ul" (margin . "4px 0 0 18px") (padding . "0"))
    (".oa-hint"
     (margin . "0 0 12px") (padding . "10px 12px")
     (border . "1px dashed var(--border)") (border-radius . "6px")
     (color . "var(--fg-muted)") (font-size . "0.9rem"))
    (".oa-quick-filters"
     (display . "flex") (align-items . "center") (flex-wrap . "wrap")
     (gap . "6px") (min-width . "0"))
    (".oa-quick-filters .webx-chip"
     (min-height . "36px") (padding . "4px 10px") (font-size . "13px"))
    (".oa-active-file-chip"
     (display . "inline-flex") (align-items . "center") (gap . "6px")
     (min-height . "34px") (padding . "4px 10px")
     (border . "1px solid var(--accent)") (border-radius . "var(--radius-control, 6px)")
     (background . "var(--bg-tint)") (color . "var(--accent)")
     (font-family . "var(--font-mono)") (font-size . "12px")
     (cursor . "pointer"))
    (".oa-section"
     (margin-bottom . "16px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius, 8px)") (overflow . "hidden")
     (background . "var(--bg-main)"))
    (".oa-section--today" (border-color . "var(--accent)"))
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
     (flex-direction . "column") (gap . "5px"))
    (".oa-item:last-child" (border-bottom . "0"))
    (".oa-item--selected"
     (background . "var(--bg-tint)")
     (box-shadow . "inset 3px 0 0 var(--accent)"))
    (".oa-item-top"
     (display . "flex") (align-items . "flex-start") (flex-wrap . "wrap")
     (gap . "6px") (min-width . "0"))
    (".oa-item-right"
     (margin-inline-start . "auto") (display . "inline-flex")
     (align-items . "center") (flex-wrap . "wrap") (gap . "6px"))
    (".oa-item-title"
     (flex . "1 1 180px") (min-width . "0") (font-size . "1rem")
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
    (".oa-file-filter-btn"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (min-width . "28px") (min-height . "28px") (padding . "4px") (margin . "0")
     (border . "1px solid var(--border)") (border-radius . "var(--radius-control, 6px)")
     (background . "var(--bg-main)") (color . "var(--fg-muted)")
     (cursor . "pointer") (text-decoration . "none") (line-height . "1"))
    (".oa-file-filter-btn:hover,.oa-file-filter-btn:focus-visible"
     (color . "var(--accent)") (border-color . "var(--accent)")
     (background . "var(--bg-tint)"))
    (".oa-icon-svg"
     (display . "block") (width . "14px") (height . "14px") (flex . "0 0 auto"))
    (".oa-capture-icon"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (min-width . "28px") (min-height . "28px") (padding . "2px 6px")
     (border . "1px solid var(--border)") (border-radius . "6px")
     (color . "var(--fg-muted)") (background . "var(--bg-main)")
     (text-decoration . "none") (font-size . "14px") (line-height . "1"))
    (".oa-capture-icon:hover,.oa-capture-icon:focus-visible"
     (color . "var(--accent)") (border-color . "var(--accent)")
     (background . "var(--bg-tint)") (text-decoration . "none"))
    (".oa-delete-icon"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (min-width . "28px") (min-height . "28px") (padding . "2px 6px")
     (border . "1px solid var(--border)") (border-radius . "var(--radius-control, 6px)")
     (color . "var(--fg-muted)") (background . "var(--bg-main)")
     (cursor . "pointer") (font-size . "14px") (line-height . "1"))
    (".oa-delete-icon:hover,.oa-delete-icon:focus-visible"
     (color . "var(--danger)") (border-color . "var(--danger)")
     (background . "var(--bg-panel)"))
    (".oa-inspector-actions"
     (display . "flex") (align-items . "center") (flex-wrap . "wrap")
     (gap . "8px") (margin-top . "10px"))
    (".oa-delete-entry-btn:hover:not(:disabled)"
     (color . "var(--danger)") (border-color . "var(--danger)"))
    (".oa-inline-body"
     (margin-top . "6px") (padding . "8px 10px")
     (border . "1px solid var(--border)") (border-radius . "6px")
     (background . "var(--bg-panel)"))
    (".oa-inline-body summary"
     (cursor . "pointer") (font-size . "12px") (font-weight . "600")
     (color . "var(--fg-muted)"))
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
     (display . "inline-flex") (align-items . "center") (flex-wrap . "wrap")
     (gap . "4px"))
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
    (".oa-mobile-toolbar [hidden]" (display . "none"))
    (".oa-cmd-item"
     (display . "flex") (align-items . "center") (gap . "8px")
     (width . "100%") (min-height . "40px")
     (padding . "6px 10px") (border . "1px solid transparent")
     (border-radius . "6px") (background . "transparent")
     (color . "var(--fg-main)") (text-align . "left") (cursor . "pointer"))
    (".oa-cmd-kind"
     (font-family . "var(--font-mono)") (font-size . "11px")
     (color . "var(--fg-muted)") (text-transform . "uppercase")
     (flex . "0 0 auto") (margin-inline-start . "auto"))
    (".oa-cmd-key"
     (font-family . "var(--font-mono)") (font-size . "12px")
     (font-weight . "700") (color . "var(--accent)") (flex . "0 0 auto"))
    (".oa-cmd-preview-title"
     (margin . "0 0 8px") (font-size . "16px") (font-weight . "600"))
    (".oa-cmd-preview-desc"
     (margin . "0 0 10px") (color . "var(--fg-muted)") (font-size . "13px"))
    ("@media (max-width: 767px)"
     (".oa-filter-popover"
      (left . "0") (right . "0") (width . "100%")
      (border-left . "0") (border-right . "0") (border-radius . "0"))
     (".oa-main" (padding . "8px 8px 16px 8px"))
     (".oa-date-steps" (padding-inline-start . "0") (border-inline-start . "0"))
     (".oa-quick-filters .webx-chip,.oa-date-steps .webx-btn"
      (min-height . "var(--tap-min)"))
     ("#oa-app .webx-header" (flex-wrap . "wrap"))
     ("#oa-app .webx-header-controls" (flex-wrap . "wrap") (max-width . "100%"))
     (".oa-capture-icon,.oa-delete-icon,.oa-file-filter-btn"
      (min-width . "var(--tap-min)") (min-height . "var(--tap-min)")))
    ("@media (min-width: 768px)"
     ("html,body" (height . "100%"))
     ("#oa-app" (height . "100dvh") (max-height . "100dvh") (overflow . "hidden"))
     (".oa-main"
      (flex . "1 1 auto") (min-height . "0")
      (display . "flex") (flex-direction . "column")
      (overflow . "hidden") (padding . "0"))
     (".oa-main .webx-workspace"
      (flex . "1 1 auto") (min-height . "0")
      (display . "flex") (flex-direction . "column") (overflow . "hidden"))
     (".oa-main .webx-workspace-body"
      (flex . "1 1 auto") (min-height . "0") (gap . "0") (overflow . "hidden"))
     (".oa-mobile-toolbar" (display . "none"))
     (".oa-main .webx-workspace-navigation"
      (flex . "0 0 var(--oa-sidebar-width, 340px)") (min-height . "0")
      (overflow-y . "auto") (padding . "12px 14px")
      (border-right . "1px solid var(--border)"))
     (".oa-main .webx-workspace-content"
      (flex . "1 1 0") (min-width . "0") (min-height . "0")
      (overflow-y . "auto") (padding . "12px 16px"))
     (".oa-main .webx-workspace-inspector"
      (flex . "0 0 22rem") (min-height . "0")
      (overflow-y . "auto") (padding . "12px 14px")
      (border-left . "1px solid var(--border)")))))

(defun orgx-web-agenda-ui--safe-href (target denote-prefix)
  "Resolve safe href for Org link TARGET with optional DENOTE-PREFIX."
  (let* ((raw (string-trim (or target "")))
         (scheme-probe (downcase (replace-regexp-in-string "[[:space:][:cntrl:]]" "" raw))))
    (cond
     ((or (string-empty-p raw)
          (string-prefix-p "javascript:" scheme-probe)
          (string-prefix-p "data:" scheme-probe)
          (string-prefix-p "vbscript:" scheme-probe))
      nil)
     ((or (string-prefix-p "http://" scheme-probe)
          (string-prefix-p "https://" scheme-probe)
          (string-prefix-p "mailto:" scheme-probe)
          (string-prefix-p "/" raw))
      raw)
     ((and (string-prefix-p "denote:" scheme-probe)
           (not (string-empty-p (or denote-prefix ""))))
      (let* ((rest (substring raw 7))
             (parts (split-string rest "::"))
             (id (car parts)))
        (when (and id (not (string-empty-p id)))
          (concat (string-remove-suffix "/" denote-prefix)
                  "/n/" (url-hexify-string id)))))
     (t nil))))

(defun orgx-web-agenda-ui--link-node (el denote-prefix)
  "Render parsed Org link element EL into safe `webx-dom' node(s)."
  (let* ((target (or (org-element-property :raw-link el) ""))
         (desc-contents (org-element-contents el))
         (label (when desc-contents
                  (mapconcat (lambda (c)
                               (if (stringp c)
                                   (substring-no-properties c)
                                 (org-element-interpret-data c)))
                             desc-contents "")))
         (display (if (and label (not (string-empty-p label))) label target))
         (href (orgx-web-agenda-ui--safe-href target denote-prefix))
         (is-denote (string-prefix-p "denote:" (downcase target)))
         (post-blank (make-string (or (org-element-property :post-blank el) 0) ?\s))
         (rendered (if href
                       `(a ,(delq nil
                                  (list (cons 'class (if is-denote "ox-link ox-link-denote" "ox-link"))
                                        (cons 'href href)
                                        (when (or (string-prefix-p "http://" href)
                                                  (string-prefix-p "https://" href))
                                          '(rel . "noopener noreferrer"))))
                           ,display)
                     display)))
    (if (string-empty-p post-blank)
        (list rendered)
      (list rendered post-blank))))

(defun orgx-web-agenda-ui--inline-nodes (text denote-prefix)
  "Convert inline Org links in TEXT into safe `webx-dom' nodes."
  (let ((parsed (org-element-parse-secondary-string (or text "") '(link))))
    (or (seq-mapcat
         (lambda (el)
           (cond
            ((stringp el) (list (substring-no-properties el)))
            ((eq (org-element-type el) 'link)
             (orgx-web-agenda-ui--link-node el denote-prefix))
            (t nil)))
         parsed)
        (list ""))))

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
                                     (href (orgx-web-agenda-ui--view-url base k span date query)))
                                `(li ((class . "oa-view-row"))
                                     (a ,(delq nil
                                               (list '(class . "oa-view-link")
                                                     (cons 'href href)
                                                     (cons 'data-oa-view-key k)
                                                     (when active '(aria-current . "page"))))
                                        (span ((class . "oa-view-key")) ,k)
                                        (span ((class . "oa-view-label")) ,(plist-get v :label))))))
                            (cdr grp)))))
             groups))))

(defun orgx-web-agenda-ui--subtitle (view)
  "Return display subtitle for VIEW, omitting redundant \"built-in\"."
  (let ((ann (string-trim (or (plist-get view :annotation) ""))))
    (unless (or (string-empty-p ann)
                (string-equal-ignore-case ann "built-in"))
      ann)))

(defun orgx-web-agenda-ui--file-icon-svg ()
  "Return inline SVG page-with-pencil icon node for file filtering."
  '(svg ((class . "oa-icon-svg")
         (width . "14") (height . "14")
         (viewBox . "0 0 24 24")
         (fill . "none") (stroke . "currentColor")
         (stroke-width . "2") (stroke-linecap . "round")
         (stroke-linejoin . "round") (aria-hidden . "true"))
        (path ((d . "M12 20h9")))
        (path ((d . "M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z")))
        (path ((d . "M14 2v6h6")))
        (path ((d . "m18.5 11.5-6 6-2.5.5.5-2.5 6-6a1.4 1.4 0 0 1 2 2Z")))))

(defun orgx-web-agenda-ui--render-item (base active-key span start-date item denote-prefix capture-prefix &optional allow-mutations)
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
         (filter-key (if (not (string-empty-p file-name)) file-name cat))
         (tags (append (plist-get item :tags) nil))
         (can-delete (and allow-mutations (not (string-empty-p file))))
         (capture-href (when (and (not (string-empty-p capture-prefix))
                                  (not (string-empty-p file)))
                         (concat capture-prefix "/?file="
                                 (url-hexify-string file)
                                 (if (string-empty-p hl-path) ""
                                   (concat "&headline=" (url-hexify-string hl-path)))))))
    `(li ((class . "oa-item")
          (data-oa-id . ,id)
          (data-oa-file . ,file)
          (data-oa-file-name . ,file-name)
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
                    ,@(orgx-web-agenda-ui--inline-nodes title denote-prefix))
              ,@(when (or tags (not (string-empty-p filter-key)) capture-href can-delete)
                  `((div ((class . "oa-item-right"))
                         ,@(when tags
                             `((span ((class . "ox-tag-group"))
                                     ,@(seq-map (lambda (tag)
                                                  `(span ((class . "ox-tag"))
                                                         ,(format ":%s:" tag)))
                                                tags))))
                         ,@(when (not (string-empty-p filter-key))
                             `((a ((class . "oa-file-filter-btn")
                                   (href . ,(orgx-web-agenda-ui--view-url
                                             base active-key span start-date filter-key))
                                   (data-oa-filter-file . ,filter-key)
                                   (aria-label . ,(format "Filter to %s" filter-key))
                                   (title . ,filter-key))
                                  ,(orgx-web-agenda-ui--file-icon-svg))))
                         ,@(when capture-href
                             `((a ((class . "oa-capture-icon")
                                   (href . ,capture-href)
                                   (aria-label . "Capture")
                                   (title . "Open in Capture"))
                                  "✎")))
                         ,@(when can-delete
                             `((button ((type . "button")
                                        (class . "oa-delete-icon")
                                        (data-oa-delete-id . ,id)
                                        (aria-label . "Delete entry")
                                        (title . "Delete entry"))
                                       "×")))))))
         ,@(when (or (not (string-empty-p time-str))
                     (not (string-empty-p extra)))
             `((div ((class . "oa-item-meta"))
                    ,@(when (not (string-empty-p time-str))
                        `((span ((class . "oa-item-time")) ,time-str)))
                    ,@(when (not (string-empty-p extra))
                        `((span ((class . "oa-item-extra")) ,extra)))))))))

(defun orgx-web-agenda-ui--render-sections (base active-key span start-date snapshot denote-prefix capture-prefix &optional allow-mutations)
  "Render agenda SNAPSHOT sections, pending state, or empty state."
  (let ((sections (append (plist-get snapshot :sections) nil))
        (pending (eq (plist-get snapshot :pending) t))
        (hint (plist-get snapshot :hint)))
    (cond
     (pending
      (webx-empty-state
       :title "Loading…"
       :message "Fetching agenda items."))
     ((or (null sections)
          (= (or (plist-get snapshot :totalCount) 0) 0))
      (webx-empty-state
       :title (if hint "Enter a query" "No matching agenda items")
       :message (or hint "Try another view, date, or search filter.")))
     (t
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
                                       base active-key span start-date
                                       item denote-prefix capture-prefix
                                       allow-mutations))
                                    items)))))
               sections))))))

(defun orgx-web-agenda-ui-page (prefix catalog snapshot)
  "Render complete SSR HTML5 page for Orgx Agenda Web mounted at PREFIX.
CATALOG is the plist from `orgx-web-agenda-views-payload' and SNAPSHOT
is the plist from `orgx-web-agenda-render-view'."
  (let* ((base (string-remove-suffix "/" (or prefix "/agenda")))
         (views (append (plist-get catalog :views) nil))
         (active-view (plist-get snapshot :view))
         (active-key (or (plist-get active-view :key)
                         (plist-get catalog :defaultView)
                         "a"))
         (is-date-based (eq (plist-get active-view :isDateBased) t))
         (pending (eq (plist-get snapshot :pending) t))
         (allow-mutations (eq (plist-get snapshot :allowMutations) t))
         (span (or (plist-get snapshot :span) "week"))
         (start-date (or (plist-get snapshot :startDate)
                         (format-time-string "%Y-%m-%d")))
         (query (or (plist-get snapshot :query) ""))
         (warnings (append (plist-get snapshot :warnings) nil))
         (denote-prefix (or (plist-get snapshot :denotePrefix)
                            (orgx-web-paths-app-prefix 'denote)))
         (capture-prefix (or (plist-get snapshot :capturePrefix)
                             (orgx-web-paths-app-prefix 'orgx-web)))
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
         (today-date (format-time-string "%Y-%m-%d"))
         (display-extra
          `((div ((class . "webx-display-group") (role . "group")
                  (aria-label . "Layout"))
                 (span ((class . "webx-display-heading")) "Layout")
                 (label ((class . "webx-display-toggle"))
                        (input ((id . "oa-opt-details-pane") (type . "checkbox")))
                        "Entry details sidebar")
                 (label ((class . "webx-display-toggle"))
                        (input ((id . "oa-opt-inline-body") (type . "checkbox")))
                        "Inline entry bodies")))))
    (webx-dom-render
     (webx-dom-page
      :title (format "Agenda · %s" (or (plist-get active-view :label) active-key))
      :full-bleed t
      :head-extra (append (webx-view-font-head) (webx-manifest-head base))
      :styles (list (webx-view-stylesheet) (orgx-web-agenda-ui-styles))
      :scripts (list (concat base "/static/agenda-app.mjs"))
      :body-attrs `((data-oa-prefix . ,base)
                    (data-oa-view . ,active-key)
                    (data-oa-span . ,span)
                    (data-oa-date . ,start-date)
                    (data-oa-query . ,query)
                    (data-oa-pending . ,(if pending "true" "false"))
                    (data-oa-allow-mutations . ,(if allow-mutations "true" "false"))
                    (data-oa-denote-prefix . ,denote-prefix)
                    (data-oa-capture-prefix . ,capture-prefix))
      :body
      `(div ((id . "oa-app")
             (data-font . "serif")
             (data-controls-display . "both")
             (data-loading . ,(if pending "true" "false"))
             (data-filter-open . "false"))
            ,(webx-brand-header
              :logo "a."
              :wordmark "agenda"
              :href (concat base "/")
              :controls
              (append
               `((div ((class . "oa-sidebar-controls"))
                      (button ((id . "oa-toggle-nav-btn") (type . "button")
                               (class . "webx-btn webx-btn--secondary")
                               (aria-expanded . "true")
                               (aria-controls . "oa-workspace-navigation")
                               (aria-label . "Toggle agenda views sidebar")
                               (title . "Toggle agenda views sidebar"))
                              ,@(webx-control-content "☰" "Views"))
                      (button ((id . "oa-toggle-inspector-btn") (type . "button")
                               (class . "webx-btn webx-btn--secondary")
                               (aria-expanded . "false")
                               (aria-controls . "oa-workspace-inspector")
                               (aria-label . "Toggle entry details sidebar")
                               (title . "Toggle entry details sidebar"))
                              ,@(webx-control-content "◨" "Details"))
                      (button ((id . "oa-toggle-filter-btn") (type . "button")
                               (class . "webx-btn webx-btn--secondary")
                               (aria-expanded . "false")
                               (aria-controls . "oa-filter-popover")
                               (aria-label . "Filter agenda")
                               (title . "Filter agenda (/)"))
                              ,@(webx-control-content "◧" "Filter")
                              (kbd ((class . "webx-keyboard-hint")) "/"))))
               sibling-links
               `((button ((id . "oa-commander-trigger") (type . "button")
                          (class . "webx-btn webx-btn--secondary")
                          (aria-label . "Open command palette")
                          (title . "Command palette (v / ⌘K)"))
                         ,@(webx-control-content "⌕" "Find")
                         (kbd ((class . "webx-keyboard-hint")) "⌘K"))
                 (button ((id . "oa-refresh-btn") (type . "button")
                          (class . "webx-btn webx-btn--secondary")
                          (aria-label . "Refresh agenda")
                          (title . "Refresh agenda (r)"))
                         ,@(webx-control-content "↻" "Refresh"))
                 ,(webx-display-menu
                   :id "oa-display" :label "Display" :icon "◐"
                   :extra display-extra)
                 (span ((id . "oa-ws-badge") (class . "webx-badge oa-ws-badge")
                        (data-state . "connecting")
                        (data-loading . ,(if pending "true" "false"))
                        (title . "Live sync status: connecting"))
                       ,(if pending
                            "Loading…"
                          (if allow-mutations "Editable" "Read-only"))))))
            (aside ((id . "oa-filter-popover") (class . "oa-filter-popover")
                    (aria-label . "Filter agenda"))
                   (h2 nil "Filter")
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
                              (label ((for . "oa-query-input")) "Filter")
                              (input ((id . "oa-query-input") (name . "q")
                                      (type . "search") (value . ,query)
                                      (placeholder . "Title, TODO, tag, file..."))))
                         (p ((class . "oa-filter-hint"))
                            "Click any file name in an item to narrow to that file.")
                         (div ((class . "oa-field"))
                              (label ((for . "oa-prio-select")) "Priority")
                              (select ((id . "oa-prio-select") (name . "priority"))
                                      (option ((value . "")) "All priorities")
                                      (option ((value . "A")) "Priority A")
                                      (option ((value . "B")) "Priority B")
                                      (option ((value . "C")) "Priority C")))
                         (div ((id . "oa-date-fields") (class . "oa-field")
                               ,@(unless is-date-based '((hidden . "hidden"))))
                              (label ((for . "oa-span-select")) "Span")
                              (select ((id . "oa-span-select") (name . "span"))
                                      ,@(seq-map
                                         (lambda (s)
                                           `(option ,(delq nil
                                                           (list (cons 'value s)
                                                                 (when (equal s span)
                                                                   '(selected . "selected"))))
                                                    ,(capitalize s)))
                                         '("day" "week" "fortnight" "month")))
                              (label ((for . "oa-date-input")) "Date")
                              (input ((id . "oa-date-input") (name . "date")
                                      (type . "date") (value . ,start-date))))
                         (div ((class . "oa-filter-actions"))
                              (button ((type . "submit") (class . "webx-btn")) "Apply")
                              (button ((id . "oa-clear-filters") (type . "button")
                                       (class . "webx-btn webx-btn--secondary"))
                                      "Clear"))))
            (main ((class . "oa-main"))
                  (div ((id . "oa-workspace") (class . "webx-workspace")
                        (data-inspector-collapsed . "true"))
                       (div ((class . "webx-workspace-body"))
                            (aside ((id . "oa-workspace-navigation")
                                    (class . "webx-workspace-navigation")
                                    (aria-label . "Agenda views"))
                                   ,(orgx-web-agenda-ui--render-sidebar
                                     base views active-key span start-date query))
                            (section ((id . "oa-workspace-content")
                                      (class . "webx-workspace-content")
                                      (aria-label . "Content"))
                                     (div ((id . "oa-content"))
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
                                                 :subtitle (orgx-web-agenda-ui--subtitle active-view)))
                                          (div ((class . "oa-controls-bar"))
                                               (div ((class . "oa-quick-filters"))
                                                    ,(webx-chip-group
                                                      :id "oa-quick-filters"
                                                      :label "Quick filters"
                                                      :active "all"
                                                      :items '((:value "all" :label "All")
                                                               (:value "todo" :label "TODO only")
                                                               (:value "scheduled" :label "Scheduled")
                                                               (:value "deadline" :label "Deadlines")))
                                                    (span ((id . "oa-file-filter-chip-slot")) ""))
                                               (div ((id . "oa-date-steps") (class . "oa-date-steps")
                                                     ,@(unless is-date-based '((hidden . "hidden"))))
                                                    (a ((id . "oa-prev-date") (class . "webx-btn webx-btn--secondary")
                                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span prev-date query)))
                                                       "‹ Prev")
                                                    (a ((id . "oa-today-date") (class . "webx-btn webx-btn--secondary")
                                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span today-date query)))
                                                       "Today")
                                                    (a ((id . "oa-next-date") (class . "webx-btn webx-btn--secondary")
                                                        (href . ,(orgx-web-agenda-ui--view-url base active-key span next-date query)))
                                                       "Next ›")))
                                          (div ((id . "oa-stream"))
                                               ,(orgx-web-agenda-ui--render-sections
                                                 base active-key span start-date
                                                 snapshot denote-prefix capture-prefix
                                                 allow-mutations))))
                            (aside ((id . "oa-workspace-inspector")
                                    (class . "webx-workspace-inspector")
                                    (aria-label . "Entry details"))
                                   (aside ((id . "oa-inspector") (class . "oa-inspector")
                                           (aria-live . "polite"))
                                          (h3 nil "Entry Details")
                                          (p ((class . "webx-empty-state-message"))
                                             "Select an item to inspect its body and drawers."))))))
            (nav ((class . "oa-mobile-toolbar") (aria-label . "Quick agenda actions"))
                 (a ((id . "oa-mobile-prev") (class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span prev-date query))
                     ,@(unless is-date-based '((hidden . "hidden"))))
                    "‹")
                 (a ((id . "oa-mobile-today") (class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span today-date query))
                     ,@(unless is-date-based '((hidden . "hidden"))))
                    "Today")
                 (a ((id . "oa-mobile-next") (class . "webx-btn webx-btn--secondary")
                     (href . ,(orgx-web-agenda-ui--view-url base active-key span next-date query))
                     ,@(unless is-date-based '((hidden . "hidden"))))
                    "›")
                 (button ((id . "oa-mobile-views-btn") (type . "button")
                          (class . "webx-btn webx-btn--secondary"))
                         "Find"))
            ,(webx-command-menu
              :id "oa-commander"
              :title "Switch view, filter, or setting…"
              :search-label "Commands, views, filters, and settings"
              :preview t))))))

(provide 'orgx-web-agenda-ui)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-agenda-ui.el ends here
