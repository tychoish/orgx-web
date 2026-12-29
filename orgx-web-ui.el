;;; orgx-web-ui.el --- Mobile-first styles and DOM for orgx-web -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Provides `webx-css' responsive stylesheets (Modus-inspired light/dark
;; palette, `100dvh' mobile shell, sticky composer, >=44px touch targets,
;; `safe-area-inset-bottom', desktop split pane) and the `webx-dom' HTML5
;; shell for Orgx Capture Web.

;;; Code:

(require 'webx-css)
(require 'webx-dom)
(require 'webx-view)

(defun orgx-web-ui-styles ()
  "Return `webx-css' rule list for Orgx Capture Web."
  `((":root"
     ("--ox-captured-bg" . "#fff6d6"))
    ("@media (prefers-color-scheme: dark)"
     (":root"
      ("--ox-captured-bg" . "#3a3214")))
    ("[data-theme=\"dark\"]"
     ("--ox-captured-bg" . "#3a3214"))
    ("[data-theme=\"light\"]"
     ("--ox-captured-bg" . "#fff6d6"))
    ("html,body"
     (margin . "0") (padding . "0") (height . "100%")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-family . "var(--font-sans)"))
    ("#ox-app"
     (display . "flex") (flex-direction . "column")
     (height . "100dvh") (max-height . "100dvh") (overflow . "hidden")
     (background . "var(--bg-main)") (color . "var(--fg-main)"))
    (".webx-header"
     (display . "flex") (align-items . "center") (gap . "10px")
     (padding . "8px 12px") (min-height . "52px")
     (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)")
     (flex . "0 0 auto"))
    (".webx-header-controls"
     (flex . "1 1 auto") (min-width . "0") (justify-content . "flex-end"))
    (".ox-target-pill"
     (display . "block") (flex . "0 1 auto") (min-width . "0")
     (max-width . "100%")
     (overflow . "hidden") (text-overflow . "ellipsis") (white-space . "nowrap")
     (padding . "6px 10px") (background . "var(--bg-soft)")
     (font-family . "var(--font-mono)") (font-size . "12px"))
    (".ox-ws-badge"
     (flex . "0 0 auto") (padding . "3px 8px"))
    (".ox-ws-badge[data-state=open]"
     (color . "var(--success)") (border-color . "var(--success)")
     (background . "var(--bg-panel)"))
    (".ox-desktop-only" (display . "none"))
    (".ox-nav"
     (display . "grid") (grid-template-columns . "repeat(4,1fr)")
     (gap . "4px") (padding . "6px 8px")
     (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)")
     (flex . "0 0 auto"))
    (".ox-nav button"
     (min-height . "var(--tap-min)") (border-radius . "var(--radius)")
     (border . "1px solid var(--border)")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-size . "14px") (font-weight . "600") (cursor . "pointer"))
    (".ox-nav button[aria-current=page]"
     (background . "var(--bg-tint)") (border-color . "var(--accent)")
     (color . "var(--accent)"))
    (".ox-workbench"
     (position . "relative") (flex . "1 1 auto") (min-height . "0")
     (display . "flex") (flex-direction . "column") (overflow . "hidden"))
    (".ox-pane"
     (flex . "1 1 auto") (min-height . "0")
     (display . "flex") (flex-direction . "column") (overflow . "hidden"))
    (".ox-pane[hidden]" (display . "none"))
    (".ox-transcript"
     (flex . "1 1 auto") (min-height . "0") (overflow-y . "auto")
     (padding . "12px") (display . "flex") (flex-direction . "column")
     (gap . "6px") (font-family . "var(--font-mono)") (font-size . "13px"))
    (".webx-shell-line"
     (padding . "6px 10px") (border-radius . "6px")
     (white-space . "pre-wrap") (overflow-wrap . "anywhere"))
    (".webx-shell-input"
     (background . "var(--bg-soft)") (font-weight . "600"))
    (".webx-shell-output"
     (background . "var(--bg-panel)") (color . "var(--fg-main)"))
    (".webx-shell-error"
     (background . "var(--bg-panel)") (color . "var(--danger)")
     (border-left . "3px solid var(--danger)"))
    (".ox-completions"
     (display . "flex") (flex-wrap . "wrap") (gap . "6px")
     (padding . "6px 10px") (background . "var(--bg-panel)")
     (border-top . "1px solid var(--border)")
     (max-height . "120px") (overflow-y . "auto"))
    (".ox-completions:empty" (display . "none"))
    (".ox-chip-bar"
     (display . "flex") (gap . "6px") (overflow-x . "auto")
     (padding . "6px 10px") (background . "var(--bg-panel)")
     (border-top . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-chip"
     (font-size . "13px") (flex . "0 0 auto"))
    (".ox-composer"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "8px 10px calc(8px + env(safe-area-inset-bottom) + var(--webx-kb-inset))")
     (background . "var(--bg-panel)")
     (border-top . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-composer input"
     (flex . "1 1 auto") (min-width . "0") (min-height . "var(--tap-min)")
     (padding . "8px 12px") (font-size . "16px"))
    (".ox-tasks-toolbar"
     (display . "flex") (flex-direction . "column") (gap . "6px")
     (padding . "8px 10px") (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-sessions-toolbar"
     (display . "flex") (gap . "8px") (align-items . "center")
     (justify-content . "space-between")
     (padding . "8px 10px") (background . "var(--bg-panel)")
     (border-bottom . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-tasks-search-row"
     (display . "flex") (gap . "6px") (align-items . "center"))
    (".ox-tasks-search-row input"
     (flex . "1 1 auto") (min-width . "0") (min-height . "40px")
     (padding . "6px 10px") (font-size . "16px"))
    (".ox-tasks-filters"
     (display . "flex") (gap . "6px") (overflow-x . "auto"))
    (".ox-tasks-tree"
     (flex . "1 1 auto") (min-height . "0") (overflow-y . "auto")
     (padding . "10px"))
    (".ox-file-group"
     (margin-bottom . "14px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius)") (overflow . "hidden"))
    (".ox-file-header"
     (padding . "8px 12px") (background . "var(--bg-panel)")
     (font-weight . "700") (font-size . "13px")
     (border-bottom . "1px solid var(--border)"))
    (".ox-node"
     (border-bottom . "1px solid var(--border)"))
    (".ox-node:last-child" (border-bottom . "none"))
    (".ox-node-captured" (background . "var(--ox-captured-bg)"))
    (".ox-node-row"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "6px 8px") (min-height . "var(--tap-min)"))
    (".ox-node-toggle"
     (min-width . "32px") (min-height . "32px")
     (border . "none") (background . "transparent")
     (color . "var(--fg-muted)") (font-size . "14px") (cursor . "pointer"))
    (".ox-node-toggle:disabled"
     (cursor . "default"))
    (".ox-todo-badge"
     (padding . "2px 7px") (border-radius . "5px")
     (border . "1px solid var(--border)")
     (background . "var(--bg-soft)") (color . "var(--fg-main)")
     (font-family . "var(--font-mono)") (font-size . "11px")
     (font-weight . "700") (cursor . "pointer"))
    (".ox-todo-badge[data-todo=DONE]"
     (color . "var(--success)") (border-color . "var(--success)"))
    (".ox-todo-badge[data-todo=INPROGRESS],.ox-todo-badge[data-todo=NEXT]"
     (color . "var(--accent)") (border-color . "var(--accent)"))
    (".ox-todo-badge[data-todo=BLOCKED]"
     (color . "var(--danger)") (border-color . "var(--danger)"))
    (".ox-node-title"
     (flex . "1 1 auto") (min-width . "0") (font-size . "14px")
     (overflow-wrap . "anywhere"))
    (".ox-tag"
     (font-size . "11px") (padding . "1px 6px") (border-radius . "999px")
     (background . "var(--bg-soft)") (color . "var(--fg-muted)"))
    (".ox-target-btn"
     (min-height . "34px") (padding . "4px 8px") (border-radius . "6px")
     (border . "1px solid var(--border)") (background . "var(--bg-main)")
     (color . "var(--fg-main)") (font-size . "12px") (cursor . "pointer"))
    (".ox-node-body"
     (padding . "0 12px 8px 40px") (font-size . "13px")
     (color . "var(--fg-muted)") (white-space . "pre-wrap"))
    (".ox-drawer"
     (padding . "6px 12px") (margin . "4px 12px 8px 40px")
     (border . "1px solid var(--border)") (border-radius . "6px")
     (background . "var(--bg-panel)") (font-size . "12px")
     (font-family . "var(--font-mono)"))
    (".ox-form"
     (padding . "14px") (display . "flex") (flex-direction . "column")
     (gap . "12px") (overflow-y . "auto"))
    (".ox-field"
     (display . "flex") (flex-direction . "column") (gap . "4px"))
    (".ox-field label"
     (font-size . "12px") (font-weight . "700") (color . "var(--fg-muted)")
     (text-transform . "uppercase") (letter-spacing . "0.04em"))
    (".ox-field input,.ox-field select,.ox-field textarea"
     (font-family . "inherit"))
    (".ox-form-actions"
     (display . "flex") (gap . "8px"))
    (".ox-sessions-list"
     (padding . "12px") (display . "flex") (flex-direction . "column")
     (gap . "8px") (overflow-y . "auto"))
    (".ox-session-card"
     (display . "flex") (flex-direction . "column") (gap . "4px")
     (padding . "12px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius)") (background . "var(--bg-panel)")
     (color . "var(--fg-main)")
     (text-align . "left") (cursor . "pointer"))
    (".ox-session-card[aria-current=true]"
     (border-color . "var(--accent)") (background . "var(--bg-tint)"))
    ("@media (min-width: 768px)"
     (".ox-desktop-only" (display . "inline-flex"))
     (".ox-nav" (display . "none"))
     (".ox-workbench"
      (display . "grid") (grid-template-columns . "minmax(340px,1fr) minmax(360px,1.15fr)"))
     (".ox-pane[data-webx-panel=shell],.ox-pane[data-webx-panel=tasks]"
      (display . "flex !important") (border-right . "1px solid var(--border)"))
     (".ox-pane[data-webx-panel=form],.ox-pane[data-webx-panel=sessions]"
      (position . "absolute") (top . "0") (right . "0") (bottom . "0")
      (width . "min(440px,95vw)") (z-index . "50")
      (background . "var(--bg-main)")
      (border-left . "1px solid var(--border)")
      (box-shadow . "-8px 0 24px rgba(0,0,0,0.16)")))))

(defun orgx-web-ui-page (prefix &optional initial-context)
  "Render the HTML5 shell page for Orgx Capture Web mounted at PREFIX.
INITIAL-CONTEXT is an optional plist with `:file', `:headline',
`:template', and `:session'."
  (let* ((base (string-remove-suffix "/" (or prefix "/capture")))
         (file-name (let ((f (plist-get initial-context :file)))
                      (if (and f (not (string-empty-p f)))
                          (file-name-nondirectory f)
                        "none")))
         (hl (or (plist-get initial-context :headline) ""))
         (tpl (or (plist-get initial-context :template) "task"))
         (pill (format "%s%s [%s]"
                       file-name
                       (if (string-empty-p hl) "" (concat ":" hl))
                       tpl)))
    (webx-dom-render
     (webx-dom-page
      :title "Orgx Capture"
      :full-bleed t
      :styles (list (webx-view-stylesheet) (orgx-web-ui-styles))
      :scripts (list (concat base "/static/capture-app.mjs"))
      :body-attrs `((data-ox-prefix . ,base))
      :body
      `(div ((id . "ox-app"))
            ,(webx-brand-header
              :logo "o."
              :wordmark "capture"
              :href (concat base "/")
              :controls
              `((div ((id . "ox-target-pill") (class . "webx-pill ox-target-pill")
                      (title . "Active capture target"))
                     ,pill)
                (button ((id . "ox-open-sessions-btn") (type . "button")
                         (class . "webx-btn webx-btn--secondary ox-desktop-only")
                         (aria-controls . "ox-sessions-pane")
                         (aria-expanded . "false")
                         (title . "Open capture shells"))
                        "Shells")
                (span ((id . "ox-ws-badge") (class . "webx-badge ox-ws-badge")
                       (data-state . "connecting"))
                      "connecting")))
            (nav ((class . "ox-nav") (aria-label . "Views"))
                 (button ((type . "button") (data-webx-tab . "shell")
                          (aria-current . "page"))
                         "Shell")
                 (button ((type . "button") (data-webx-tab . "tasks"))
                         "Tasks")
                 (button ((type . "button") (data-webx-tab . "form"))
                         "Form")
                 (button ((type . "button") (data-webx-tab . "sessions"))
                         "Shells"))
            (div ((class . "ox-workbench"))
                 (section ((class . "ox-pane") (data-webx-panel . "shell")
                           (aria-label . "Capture Shell"))
                          (div ((id . "ox-transcript") (class . "ox-transcript")
                                (role . "log") (aria-live . "polite"))
                               "")
                          (div ((id . "ox-completions") (class . "ox-completions")
                                (aria-label . "Slash command completions"))
                               "")
                          (div ((class . "ox-chip-bar")
                                (aria-label . "Quick commands"))
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/target "))
                                       "/target")
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/template "))
                                       "/template")
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/form"))
                                       "/form")
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/undo"))
                                       "/undo")
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/recent"))
                                       "/recent")
                               (button ((type . "button") (class . "webx-chip ox-chip")
                                        (data-ox-chip . "/help"))
                                       "/help"))
                          (form ((id . "ox-shell-form") (class . "ox-composer"))
                                (input ((id . "ox-shell-input") (type . "text")
                                        (autocomplete . "off")
                                        (enterkeyhint . "send")
                                        (placeholder . "Capture task, title; body, or /command")))
                                (button ((id . "ox-open-form-btn") (type . "button")
                                         (class . "webx-btn webx-btn--secondary")
                                         (title . "Open capture form (;)"))
                                        ";")
                                (button ((type . "submit")
                                         (class . "webx-btn"))
                                        "Send")))
                 (section ((class . "ox-pane") (data-webx-panel . "tasks")
                           (hidden . "hidden") (aria-label . "Task Explorer"))
                          (div ((class . "ox-tasks-toolbar"))
                               (div ((class . "ox-tasks-search-row"))
                                    (input ((id . "ox-task-search") (type . "search")
                                            (placeholder . "Filter headings, TODOs, #tags...")))
                                    (button ((id . "ox-task-refresh") (type . "button")
                                             (class . "webx-btn webx-btn--secondary"))
                                            "Sync"))
                               (div ((id . "ox-task-filters") (class . "ox-tasks-filters"))
                                    (button ((type . "button") (class . "webx-chip ox-chip")
                                             (data-ox-filter . "all")
                                             (aria-pressed . "true"))
                                            "All")
                                    (button ((type . "button") (class . "webx-chip ox-chip")
                                             (data-ox-filter . "TODO")
                                             (aria-pressed . "false"))
                                            "TODO")
                                    (button ((type . "button") (class . "webx-chip ox-chip")
                                             (data-ox-filter . "INPROGRESS")
                                             (aria-pressed . "false"))
                                            "INPROGRESS")
                                    (button ((type . "button") (class . "webx-chip ox-chip")
                                             (data-ox-filter . "captured")
                                             (aria-pressed . "false"))
                                            "Session Captures")))
                          (div ((id . "ox-tasks-tree") (class . "ox-tasks-tree"))
                               ""))
                 (section ((class . "ox-pane") (data-webx-panel . "form")
                           (hidden . "hidden") (aria-label . "Capture Form"))
                          (form ((id . "ox-capture-form") (class . "ox-form"))
                                (div ((class . "ox-field"))
                                     (label ((for . "ox-form-title")) "Title")
                                     (input ((id . "ox-form-title") (name . "title")
                                             (type . "text") (required . "required"))))
                                (div ((class . "ox-field"))
                                     (label ((for . "ox-form-template")) "Template")
                                     (select ((id . "ox-form-template") (name . "template")) ""))
                                (div ((class . "ox-field"))
                                     (label ((for . "ox-form-file")) "Target File")
                                     (input ((id . "ox-form-file") (name . "file")
                                             (type . "text"))))
                                (div ((class . "ox-field"))
                                     (label ((for . "ox-form-headline")) "Headline Path")
                                     (input ((id . "ox-form-headline") (name . "headline")
                                             (type . "text") (list . "ox-headline-options")))
                                     (datalist ((id . "ox-headline-options")) ""))
                                (div ((class . "ox-field"))
                                     (label ((for . "ox-form-body")) "Body")
                                     (textarea ((id . "ox-form-body") (name . "body")
                                                (rows . "5"))
                                               ""))
                                (div ((class . "ox-form-actions"))
                                     (button ((id . "ox-form-submit") (type . "submit")
                                              (class . "webx-btn"))
                                             "Capture")
                                     (button ((id . "ox-form-cancel") (type . "button")
                                              (class . "webx-btn webx-btn--secondary"))
                                             "Cancel"))
                                (div ((id . "ox-form-status") (role . "status")) "")))
                 (section ((id . "ox-sessions-pane") (class . "ox-pane")
                           (data-webx-panel . "sessions")
                           (hidden . "hidden") (aria-label . "Capture Sessions"))
                          (div ((class . "ox-sessions-toolbar"))
                               (button ((id . "ox-new-session") (type . "button")
                                        (class . "webx-btn"))
                                       "+ New Capture Shell")
                               (button ((id . "ox-sessions-close") (type . "button")
                                        (class . "webx-btn webx-btn--secondary ox-desktop-only")
                                        (aria-label . "Close capture shells"))
                                       "Close"))
                          (div ((id . "ox-sessions-list") (class . "ox-sessions-list"))
                               ""))))))))

(provide 'orgx-web-ui)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-ui.el ends here
