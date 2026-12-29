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
     ("--ox-bg" . "#ffffff")
     ("--ox-panel" . "#f5f6f8")
     ("--ox-soft" . "#e8ecf2")
     ("--ox-tint" . "#edf0ff")
     ("--ox-ink" . "#19212d")
     ("--ox-muted" . "#526073")
     ("--ox-line" . "#d5dce5")
     ("--ox-accent" . "#3548cf")
     ("--ox-ok" . "#006800")
     ("--ox-err" . "#a60000")
     ("--ox-warn" . "#8a5300")
     ("--ox-captured-bg" . "#fff6d6")
     ("--ox-font-sans" . "system-ui,-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif")
     ("--ox-font-mono" . "'Source Code Pro',ui-monospace,SFMono-Regular,Consolas,monospace")
     ("--webx-kb-inset" . "0px"))
    ("@media (prefers-color-scheme: dark)"
     (":root"
      ("--ox-bg" . "#151a23")
      ("--ox-panel" . "#1e2531")
      ("--ox-soft" . "#283244")
      ("--ox-tint" . "#252e4b")
      ("--ox-ink" . "#e7ecf5")
      ("--ox-muted" . "#b2bed0")
      ("--ox-line" . "#3a4658")
      ("--ox-accent" . "#a7b5ff")
      ("--ox-ok" . "#44bc44")
      ("--ox-err" . "#ff5f59")
      ("--ox-warn" . "#d0bc00")
      ("--ox-captured-bg" . "#3a3214")))
    ("html,body"
     (margin . "0") (padding . "0") (height . "100%")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-family . "var(--ox-font-sans)"))
    (".webx-main"
     (max-width . "none") (padding . "0") (margin . "0"))
    ("#ox-app"
     (display . "flex") (flex-direction . "column")
     (height . "100dvh") (max-height . "100dvh") (overflow . "hidden")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)"))
    (".ox-header"
     (display . "flex") (align-items . "center") (gap . "10px")
     (padding . "8px 12px") (min-height . "52px")
     (background . "var(--ox-panel)")
     (border-bottom . "1px solid var(--ox-line)")
     (flex . "0 0 auto"))
    (".ox-brand"
     (display . "inline-flex") (align-items . "center") (gap . "8px")
     (font-weight . "700") (font-size . "15px")
     (color . "var(--ox-ink)") (text-decoration . "none")
     (white-space . "nowrap"))
    (".ox-logo"
     (display . "grid") (place-items . "center")
     (width . "28px") (height . "28px") (border-radius . "7px")
     (background . "var(--ox-ink)") (color . "var(--ox-bg)")
     (font-family . "var(--ox-font-mono)") (font-weight . "700")
     (font-size . "14px"))
    (".ox-target-pill"
     (flex . "1 1 auto") (min-width . "0")
     (overflow . "hidden") (text-overflow . "ellipsis") (white-space . "nowrap")
     (padding . "6px 10px") (border-radius . "999px")
     (background . "var(--ox-soft)") (border . "1px solid var(--ox-line)")
     (font-family . "var(--ox-font-mono)") (font-size . "12px")
     (color . "var(--ox-ink)"))
    (".ox-ws-badge"
     (flex . "0 0 auto") (font-size . "11px") (font-weight . "600")
     (padding . "3px 8px") (border-radius . "999px")
     (border . "1px solid var(--ox-line)") (color . "var(--ox-muted)"))
    (".ox-ws-badge[data-state=open]"
     (color . "var(--ox-ok)") (border-color . "var(--ox-ok)"))
    (".ox-ws-badge[data-state=error],.ox-ws-badge[data-state=closed]"
     (color . "var(--ox-err)") (border-color . "var(--ox-err)"))
    (".ox-nav"
     (display . "grid") (grid-template-columns . "repeat(4,1fr)")
     (gap . "4px") (padding . "6px 8px")
     (background . "var(--ox-panel)")
     (border-bottom . "1px solid var(--ox-line)")
     (flex . "0 0 auto"))
    (".ox-nav button"
     (min-height . "44px") (border-radius . "8px")
     (border . "1px solid var(--ox-line)")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-size . "14px") (font-weight . "600") (cursor . "pointer"))
    (".ox-nav button[aria-current=page]"
     (background . "var(--ox-tint)") (border-color . "var(--ox-accent)")
     (color . "var(--ox-accent)"))
    (".ox-workbench"
     (flex . "1 1 auto") (min-height . "0")
     (display . "flex") (flex-direction . "column") (overflow . "hidden"))
    (".ox-pane"
     (flex . "1 1 auto") (min-height . "0")
     (display . "flex") (flex-direction . "column") (overflow . "hidden"))
    (".ox-pane[hidden]" (display . "none"))
    (".ox-transcript"
     (flex . "1 1 auto") (min-height . "0") (overflow-y . "auto")
     (padding . "12px") (display . "flex") (flex-direction . "column")
     (gap . "6px") (font-family . "var(--ox-font-mono)") (font-size . "13px"))
    (".webx-shell-line"
     (padding . "6px 10px") (border-radius . "6px")
     (white-space . "pre-wrap") (overflow-wrap . "anywhere"))
    (".webx-shell-input"
     (background . "var(--ox-soft)") (font-weight . "600"))
    (".webx-shell-output"
     (background . "var(--ox-panel)") (color . "var(--ox-ink)"))
    (".webx-shell-error"
     (background . "var(--ox-panel)") (color . "var(--ox-err)")
     (border-left . "3px solid var(--ox-err)"))
    (".ox-completions"
     (display . "flex") (flex-wrap . "wrap") (gap . "6px")
     (padding . "6px 10px") (background . "var(--ox-panel)")
     (border-top . "1px solid var(--ox-line)")
     (max-height . "120px") (overflow-y . "auto"))
    (".ox-completions:empty" (display . "none"))
    (".ox-chip-bar"
     (display . "flex") (gap . "6px") (overflow-x . "auto")
     (padding . "6px 10px") (background . "var(--ox-panel)")
     (border-top . "1px solid var(--ox-line)") (flex . "0 0 auto"))
    (".ox-chip"
     (min-height . "36px") (padding . "4px 12px") (border-radius . "999px")
     (border . "1px solid var(--ox-line)") (background . "var(--ox-bg)")
     (color . "var(--ox-ink)") (font-size . "13px") (white-space . "nowrap")
     (cursor . "pointer") (flex . "0 0 auto"))
    (".ox-chip[aria-pressed=true]"
     (background . "var(--ox-tint)") (border-color . "var(--ox-accent)")
     (color . "var(--ox-accent)"))
    (".ox-composer"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "8px 10px calc(8px + env(safe-area-inset-bottom) + var(--webx-kb-inset))")
     (background . "var(--ox-panel)")
     (border-top . "1px solid var(--ox-line)") (flex . "0 0 auto"))
    (".ox-composer input"
     (flex . "1 1 auto") (min-width . "0") (min-height . "44px")
     (padding . "8px 12px") (border-radius . "8px")
     (border . "1px solid var(--ox-line)")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-size . "16px"))
    (".ox-btn"
     (min-height . "44px") (min-width . "44px") (padding . "8px 14px")
     (border-radius . "8px") (border . "1px solid var(--ox-line)")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-size . "14px") (font-weight . "600") (cursor . "pointer"))
    (".ox-btn-primary"
     (background . "var(--ox-accent)") (border-color . "var(--ox-accent)")
     (color . "#ffffff"))
    (".ox-tasks-toolbar"
     (display . "flex") (flex-direction . "column") (gap . "6px")
     (padding . "8px 10px") (background . "var(--ox-panel)")
     (border-bottom . "1px solid var(--ox-line)") (flex . "0 0 auto"))
    (".ox-tasks-search-row"
     (display . "flex") (gap . "6px") (align-items . "center"))
    (".ox-tasks-search-row input"
     (flex . "1 1 auto") (min-height . "40px") (padding . "6px 10px")
     (border-radius . "8px") (border . "1px solid var(--ox-line)")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-size . "16px"))
    (".ox-tasks-filters"
     (display . "flex") (gap . "6px") (overflow-x . "auto"))
    (".ox-tasks-tree"
     (flex . "1 1 auto") (min-height . "0") (overflow-y . "auto")
     (padding . "10px"))
    (".ox-file-group"
     (margin-bottom . "14px") (border . "1px solid var(--ox-line)")
     (border-radius . "8px") (overflow . "hidden"))
    (".ox-file-header"
     (padding . "8px 12px") (background . "var(--ox-panel)")
     (font-weight . "700") (font-size . "13px")
     (border-bottom . "1px solid var(--ox-line)"))
    (".ox-node"
     (border-bottom . "1px solid var(--ox-line)"))
    (".ox-node:last-child" (border-bottom . "none"))
    (".ox-node-captured" (background . "var(--ox-captured-bg)"))
    (".ox-node-row"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "6px 8px") (min-height . "44px"))
    (".ox-node-toggle"
     (min-width . "32px") (min-height . "32px")
     (border . "none") (background . "transparent")
     (color . "var(--ox-muted)") (font-size . "14px") (cursor . "pointer"))
    (".ox-todo-badge"
     (padding . "2px 7px") (border-radius . "5px")
     (border . "1px solid var(--ox-line)")
     (background . "var(--ox-soft)") (color . "var(--ox-ink)")
     (font-family . "var(--ox-font-mono)") (font-size . "11px")
     (font-weight . "700") (cursor . "pointer"))
    (".ox-todo-badge[data-todo=DONE]"
     (color . "var(--ox-ok)") (border-color . "var(--ox-ok)"))
    (".ox-todo-badge[data-todo=INPROGRESS],.ox-todo-badge[data-todo=NEXT]"
     (color . "var(--ox-accent)") (border-color . "var(--ox-accent)"))
    (".ox-todo-badge[data-todo=BLOCKED]"
     (color . "var(--ox-err)") (border-color . "var(--ox-err)"))
    (".ox-node-title"
     (flex . "1 1 auto") (min-width . "0") (font-size . "14px")
     (overflow-wrap . "anywhere"))
    (".ox-tag"
     (font-size . "11px") (padding . "1px 6px") (border-radius . "999px")
     (background . "var(--ox-soft)") (color . "var(--ox-muted)"))
    (".ox-target-btn"
     (min-height . "34px") (padding . "4px 8px") (border-radius . "6px")
     (border . "1px solid var(--ox-line)") (background . "var(--ox-bg)")
     (color . "var(--ox-ink)") (font-size . "12px") (cursor . "pointer"))
    (".ox-node-body"
     (padding . "0 12px 8px 40px") (font-size . "13px")
     (color . "var(--ox-muted)") (white-space . "pre-wrap"))
    (".ox-drawer"
     (padding . "6px 12px") (margin . "4px 12px 8px 40px")
     (border . "1px solid var(--ox-line)") (border-radius . "6px")
     (background . "var(--ox-panel)") (font-size . "12px")
     (font-family . "var(--ox-font-mono)"))
    (".ox-form"
     (padding . "14px") (display . "flex") (flex-direction . "column")
     (gap . "12px") (overflow-y . "auto"))
    (".ox-field"
     (display . "flex") (flex-direction . "column") (gap . "4px"))
    (".ox-field label"
     (font-size . "12px") (font-weight . "700") (color . "var(--ox-muted)")
     (text-transform . "uppercase") (letter-spacing . "0.04em"))
    (".ox-field input,.ox-field select,.ox-field textarea"
     (min-height . "44px") (padding . "8px 10px") (border-radius . "8px")
     (border . "1px solid var(--ox-line)")
     (background . "var(--ox-bg)") (color . "var(--ox-ink)")
     (font-size . "16px") (font-family . "inherit"))
    (".ox-sessions-list"
     (padding . "12px") (display . "flex") (flex-direction . "column")
     (gap . "8px") (overflow-y . "auto"))
    (".ox-session-card"
     (display . "flex") (flex-direction . "column") (gap . "4px")
     (padding . "12px") (border . "1px solid var(--ox-line)")
     (border-radius . "8px") (background . "var(--ox-panel)")
     (text-align . "left") (cursor . "pointer"))
    (".ox-session-card[aria-current=true]"
     (border-color . "var(--ox-accent)") (background . "var(--ox-tint)"))
    ("@media (min-width: 768px)"
     (".ox-nav" (display . "none"))
     (".ox-workbench"
      (display . "grid") (grid-template-columns . "minmax(340px,1fr) minmax(360px,1.15fr)"))
     (".ox-pane[data-webx-panel=shell],.ox-pane[data-webx-panel=tasks]"
      (display . "flex !important") (border-right . "1px solid var(--ox-line)"))
     (".ox-pane[data-webx-panel=form],.ox-pane[data-webx-panel=sessions]"
      (position . "fixed") (top . "52px") (right . "0") (bottom . "0")
      (width . "min(440px,95vw)") (z-index . "50")
      (background . "var(--ox-bg)")
      (border-left . "1px solid var(--ox-line)")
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
      :styles (list (orgx-web-ui-styles))
      :scripts (list (concat base "/static/capture-app.mjs"))
      :body-attrs `((data-ox-prefix . ,base))
      :body
      `(div ((id . "ox-app") (data-prefix . ,base))
            (header ((class . "ox-header"))
                    (a ((class . "ox-brand") (href . ,(concat base "/")))
                       (span ((class . "ox-logo") (aria-hidden . "true")) "o.")
                       (span nil "capture"))
                    (div ((id . "ox-target-pill") (class . "ox-target-pill")
                          (title . "Active capture target"))
                         ,pill)
                    (span ((id . "ox-ws-badge") (class . "ox-ws-badge")
                           (data-state . "connecting"))
                          "connecting"))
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
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/target "))
                                       "/target")
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/template "))
                                       "/template")
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/form"))
                                       "/form")
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/undo"))
                                       "/undo")
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/recent"))
                                       "/recent")
                               (button ((type . "button") (class . "ox-chip")
                                        (data-ox-chip . "/help"))
                                       "/help"))
                          (form ((id . "ox-shell-form") (class . "ox-composer"))
                                (input ((id . "ox-shell-input") (type . "text")
                                        (autocomplete . "off")
                                        (enterkeyhint . "send")
                                        (placeholder . "Capture task, title; body, or /command")))
                                (button ((id . "ox-open-form-btn") (type . "button")
                                         (class . "ox-btn")
                                         (title . "Open capture form (;)"))
                                        ";")
                                (button ((type . "submit")
                                         (class . "ox-btn ox-btn-primary"))
                                        "Send")))
                 (section ((class . "ox-pane") (data-webx-panel . "tasks")
                           (hidden . "hidden") (aria-label . "Task Explorer"))
                          (div ((class . "ox-tasks-toolbar"))
                               (div ((class . "ox-tasks-search-row"))
                                    (input ((id . "ox-task-search") (type . "search")
                                            (placeholder . "Filter headings, TODOs, #tags...")))
                                    (button ((id . "ox-task-refresh") (type . "button")
                                             (class . "ox-btn"))
                                            "Sync"))
                               (div ((id . "ox-task-filters") (class . "ox-tasks-filters"))
                                    (button ((type . "button") (class . "ox-chip")
                                             (data-ox-filter . "all")
                                             (aria-pressed . "true"))
                                            "All")
                                    (button ((type . "button") (class . "ox-chip")
                                             (data-ox-filter . "TODO")
                                             (aria-pressed . "false"))
                                            "TODO")
                                    (button ((type . "button") (class . "ox-chip")
                                             (data-ox-filter . "INPROGRESS")
                                             (aria-pressed . "false"))
                                            "INPROGRESS")
                                    (button ((type . "button") (class . "ox-chip")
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
                                (div ((style . "display:flex;gap:8px;"))
                                     (button ((type . "submit")
                                              (class . "ox-btn ox-btn-primary"))
                                             "Capture")
                                     (button ((id . "ox-form-cancel") (type . "button")
                                              (class . "ox-btn"))
                                             "Cancel"))
                                (div ((id . "ox-form-status") (role . "status")) "")))
                 (section ((class . "ox-pane") (data-webx-panel . "sessions")
                           (hidden . "hidden") (aria-label . "Capture Sessions"))
                          (div ((class . "ox-tasks-toolbar"))
                               (button ((id . "ox-new-session") (type . "button")
                                        (class . "ox-btn ox-btn-primary"))
                                       "+ New Capture Shell"))
                          (div ((id . "ox-sessions-list") (class . "ox-sessions-list"))
                               ""))))))))

(provide 'orgx-web-ui)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-ui.el ends here
