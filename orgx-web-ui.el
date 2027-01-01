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

(require 'orgx-web-manifest)
(require 'orgx-web-paths)
(require 'webx-apps)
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
     (min-height . "0") (overflow . "hidden")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-family . "var(--font-ui)"))
    (".webx-shell"
     (height . "100%") (min-height . "0") (overflow . "hidden"))
    (".webx-main--full-bleed"
     (padding . "0") (min-height . "0") (overflow . "hidden"))
    ("#ox-app"
     (display . "flex") (flex-direction . "column")
     (height . "calc(100dvh - var(--webx-kb-inset, 0px))")
     (max-height . "calc(100dvh - var(--webx-kb-inset, 0px))") (overflow . "hidden")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-family . "var(--font-ui)"))
    (".webx-header"
     (flex . "0 0 auto"))
    (".webx-header-controls"
     (flex . "1 1 auto") (min-width . "0") (justify-content . "flex-end"))
    (".ox-target-pill"
     (display . "inline-flex") (align-items . "center") (gap . "3px")
     (flex . "0 1 auto") (min-width . "0") (max-width . "100%")
     (overflow . "hidden") (text-overflow . "ellipsis") (white-space . "nowrap")
     (min-height . "36px") (padding . "6px 10px") (background . "var(--bg-panel)")
     (border-radius . "var(--radius-control, 6px)")
     (font-family . "var(--font-mono)") (font-size . "12px"))
    (".ox-target-pill .ox-link,.ox-target-pill .ox-link-file,.ox-target-pill .ox-link-internal"
     (white-space . "nowrap"))
    (".ox-ws-badge"
     (flex . "0 0 auto") (display . "inline-flex") (align-items . "center")
     (gap . "5px") (min-height . "36px") (padding . "6px 10px")
     (border-radius . "var(--radius-control, 6px)")
     (font-family . "var(--font-mono)") (font-size . "11px"))
    (".ox-ws-badge::before"
     (content . "''") (width . "6px") (height . "6px")
     (border-radius . "999px") (background . "currentColor"))
    (".ox-ws-badge[data-state=open]"
     (color . "var(--success)") (border-color . "var(--success)")
     (background . "var(--bg-main)"))
    (".ox-ws-badge[data-state=closed],.ox-ws-badge[data-state=error]"
     (color . "var(--danger)") (border-color . "var(--danger)")
     (background . "var(--bg-main)"))
    (".ox-desktop-only" (display . "none"))
    (".ox-nav"
     (display . "grid") (grid-template-columns . "repeat(4,1fr)")
     (gap . "4px") (padding . "4px 8px")
     (background . "var(--bg-main)")
     (border-bottom . "1px solid var(--border)")
     (flex . "0 0 auto"))
    (".ox-nav .webx-tab"
     (width . "100%") (border-radius . "var(--radius-control, 6px)")
     (border . "1px solid var(--border)") (font-size . "14px")
     (font-weight . "600"))
    (".ox-nav .webx-tab[aria-selected=true],.ox-nav .webx-tab[aria-current=page]"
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
     (padding . "14px") (display . "flex") (flex-direction . "column")
     (gap . "6px") (font-family . "var(--font-mono)") (font-size . "13px")
     (line-height . "1.55"))
    (".webx-shell-line"
     (padding . "6px 10px") (border-radius . "6px")
     (white-space . "pre-wrap") (overflow-wrap . "anywhere"))
    (".webx-shell-input"
     (background . "var(--bg-panel)") (border . "1px solid var(--border)")
     (font-weight . "600"))
    (".webx-shell-output"
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (border-left . "2px solid var(--border)"))
    (".webx-shell-error"
     (background . "var(--bg-panel)") (color . "var(--danger)")
     (border-left . "3px solid var(--danger)"))
    (".ox-link"
     (color . "var(--accent)") (text-decoration . "underline")
     (text-underline-offset . "2px"))
    (".ox-link:hover"
     (color . "var(--accent-strong)"))
    (".ox-link-file"
     (font-family . "var(--font-mono)") (font-size . "0.95em")
     (color . "var(--fg-muted)") (text-decoration . "underline dotted"))
    (".ox-link-denote"
     (color . "var(--accent)") (text-decoration . "underline")
     (text-decoration-style . "solid") (text-underline-offset . "2px"))
    (".ox-link-unresolved"
     (color . "var(--fg-muted)") (text-decoration . "underline dotted")
     (cursor . "help"))
    (".ox-link-internal"
     (font-family . "var(--font-mono)") (font-size . "0.92em")
     (color . "var(--accent)") (text-decoration . "underline dotted")
     (cursor . "help"))
    (".ox-completions"
     (display . "flex") (flex-wrap . "wrap") (gap . "6px")
     (padding . "6px 10px") (background . "var(--bg-panel)")
     (border-top . "1px solid var(--border)")
     (max-height . "120px") (overflow-y . "auto"))
    (".ox-completions:empty" (display . "none"))
    (".ox-chip"
     (font-family . "var(--font-ui)") (font-size . "13px") (flex . "0 0 auto")
     (min-height . "34px") (padding . "4px 12px"))
    (".ox-composer"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "8px 10px calc(8px + env(safe-area-inset-bottom))")
     (background . "var(--bg-main)")
     (border-top . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-composer input"
     (flex . "1 1 auto") (min-width . "0") (min-height . "var(--tap-min)")
     (padding . "8px 12px") (font-size . "16px"))
    (".ox-commands-menu"
     (flex . "0 0 auto") (position . "relative") (display . "inline-block"))
    (".ox-commands-menu .ox-commands-trigger"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (gap . "5px") (min-height . "var(--tap-min)") (min-width . "var(--tap-min)")
     (padding . "0 11px") (border-radius . "var(--radius-control, 6px)")
     (border . "1px solid var(--border)") (background . "var(--bg-main)")
     (color . "var(--fg-main)") (font-family . "var(--font-ui)")
     (font-size . "14px") (font-weight . "600") (cursor . "pointer")
     (transition . "background-color 120ms ease,border-color 120ms ease,color 120ms ease"))
    (".ox-commands-menu .ox-commands-trigger::after" (content . "'▴'") (font-size . "0.8em"))
    (".ox-commands-menu .ox-commands-trigger:hover"
     (background . "var(--bg-panel)") (border-color . "var(--border-strong)"))
    (".ox-commands-menu[open] > .ox-commands-trigger"
     (background . "var(--bg-tint)") (border-color . "var(--accent)")
     (color . "var(--accent)"))
    (".ox-commands-menu > .webx-popup-menu-list"
     (position . "absolute") (top . "auto") (bottom . "calc(100% + 6px)")
     (left . "0") (right . "auto") (z-index . "60")
     (width . "min(280px, calc(100vw - 24px))") (min-width . "14rem")
     (max-width . "calc(100vw - 24px)") (max-height . "min(60dvh, 340px)")
     (overflow-y . "auto") (margin . "0")
     (box-shadow . "0 -6px 24px rgba(0,0,0,0.16)"))
    (".ox-commands-menu .webx-popup-menu-item"
     (min-height . "40px") (padding . "6px 10px"))
    (".ox-commands-menu .webx-popup-menu-label"
     (font-family . "var(--font-mono)") (font-size . "13px") (font-weight . "600"))
    (".ox-commands-menu .webx-popup-menu-desc"
     (font-family . "var(--font-ui)") (font-size . "12px") (color . "var(--fg-muted)"))
    (".ox-tasks-toolbar"
     (display . "flex") (flex-direction . "column") (gap . "8px")
     (padding . "10px 12px") (background . "var(--bg-main)")
     (border-bottom . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-sessions-toolbar"
     (display . "flex") (gap . "8px") (align-items . "center")
     (justify-content . "space-between")
     (padding . "10px 12px") (background . "var(--bg-main)")
     (border-bottom . "1px solid var(--border)") (flex . "0 0 auto"))
    (".ox-tasks-search-row"
     (display . "flex") (gap . "6px") (align-items . "center"))
    (".ox-tasks-search-row input"
     (flex . "1 1 auto") (min-width . "0") (min-height . "36px")
     (padding . "6px 10px") (font-size . "15px")
     (border-radius . "var(--radius-control, 6px)"))
    (".ox-recent-panel"
     (flex . "0 0 auto") (border-bottom . "1px solid var(--border)")
     (background . "var(--bg-panel)") (font-size . "13px"))
    (".ox-recent-panel[hidden]" (display . "none"))
    (".ox-recent-panel summary"
     (cursor . "pointer") (padding . "7px 12px")
     (font-weight . "600") (color . "var(--fg-muted)"))
    (".ox-recent-list"
     (list-style . "none") (margin . "0") (padding . "0 12px 10px")
     (display . "flex") (flex-direction . "column") (gap . "6px"))
    (".ox-recent-item"
     (display . "flex") (align-items . "center") (gap . "8px")
     (padding . "6px 8px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius-control, 6px)")
     (background . "var(--bg-main)"))
    (".ox-recent-info"
     (flex . "1 1 auto") (min-width . "0")
     (display . "flex") (flex-direction . "column") (gap . "1px"))
    (".ox-recent-title"
     (overflow . "hidden") (text-overflow . "ellipsis")
     (white-space . "nowrap") (font-weight . "500"))
    (".ox-recent-file"
     (font-family . "var(--font-mono)") (font-size . "11px")
     (color . "var(--fg-muted)"))
    (".ox-recent-delete-btn"
     (flex . "0 0 auto") (min-height . "32px") (min-width . "32px")
     (padding . "4px 10px") (font-size . "12px"))
    (".ox-recent-delete-btn:hover:not(:disabled)"
     (border-color . "var(--danger)") (color . "var(--danger)"))
    (".ox-tasks-filters"
     (display . "flex") (gap . "6px") (align-items . "center")
     (overflow-x . "auto") (min-width . "0"))
    (".ox-tasks-filters .webx-chips"
     (flex . "0 0 auto") (overflow-x . "visible") (align-items . "center"))
    ("#ox-app .ox-tasks-filters .webx-chip"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (flex . "0 0 auto") (min-height . "36px") (padding . "5px 10px")
     (font-family . "var(--font-ui)") (font-size . "13px")
     (font-weight . "500") (line-height . "1.3")
     (border-radius . "var(--radius-control, 6px)"))
    (".ox-tasks-tree"
     (flex . "1 1 auto") (min-height . "0") (overflow-y . "auto")
     (padding . "12px"))
    (".ox-file-group"
     (margin-bottom . "14px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius)") (overflow . "hidden")
     (background . "var(--bg-main)"))
    (".ox-file-header"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "6px 10px") (background . "var(--bg-panel)")
     (font-family . "var(--font-mono)") (font-weight . "600") (font-size . "13px")
     (border-bottom . "1px solid var(--border)"))
    (".ox-file-group[data-open=false] > .ox-file-header"
     (border-bottom . "0"))
    (".ox-file-title"
     (flex . "1 1 auto") (min-width . "0")
     (cursor . "pointer") (overflow-wrap . "anywhere"))
    (".ox-node"
     (border-bottom . "1px solid var(--border)"))
    (".ox-node:last-child" (border-bottom . "none"))
    (".ox-node-captured" (background . "var(--ox-captured-bg)"))
    (".ox-node[data-level=\"1\"] > .ox-node-row"
     (background . "var(--bg-panel)")
     (border-left . "3px solid var(--accent)")
     (padding-top . "8px") (padding-bottom . "8px"))
    (".ox-node[data-level=\"1\"] > .ox-node-row .ox-node-title"
     (font-size . "17px") (font-weight . "700") (color . "var(--fg-main)")
     (letter-spacing . "-0.01em"))
    (".ox-node[data-level=\"2\"] > .ox-node-row"
     (border-left . "2px solid var(--border-strong)"))
    (".ox-node[data-level=\"2\"] > .ox-node-row .ox-node-title"
     (font-size . "15.5px") (font-weight . "600") (color . "var(--fg-main)"))
    (".ox-node[data-level=\"3\"] > .ox-node-row"
     (border-left . "2px solid var(--border)"))
    (".ox-node[data-level=\"3\"] > .ox-node-row .ox-node-title"
     (font-size . "15px") (font-weight . "500") (color . "var(--fg-main)"))
    (".ox-node[data-level=\"4\"] > .ox-node-row,.ox-node[data-level=\"5\"] > .ox-node-row,.ox-node[data-level=\"6\"] > .ox-node-row"
     (border-left . "1px solid var(--border)"))
    (".ox-node[data-level=\"4\"] > .ox-node-row .ox-node-title,.ox-node[data-level=\"5\"] > .ox-node-row .ox-node-title,.ox-node[data-level=\"6\"] > .ox-node-row .ox-node-title"
     (font-size . "14.5px") (font-weight . "400") (color . "var(--fg-muted)"))
    (".ox-node-row"
     (display . "flex") (align-items . "center") (gap . "6px")
     (padding . "6px 10px") (min-height . "var(--tap-min)")
     (transition . "background-color 100ms ease"))
    (".ox-node-row:hover" (background . "var(--bg-panel)"))
    (".ox-node[data-level=\"1\"] > .ox-node-row:hover" (background . "var(--bg-tint)"))
    (".ox-node-toggle"
     (min-width . "28px") (min-height . "28px")
     (border . "1px solid transparent") (border-radius . "4px")
     (background . "transparent")
     (color . "var(--fg-muted)") (font-size . "13px") (cursor . "pointer"))
    (".ox-node-toggle:hover:not(:disabled)"
     (color . "var(--accent)") (border-color . "var(--border)")
     (background . "var(--bg-main)"))
    (".ox-node-toggle:disabled"
     (cursor . "default"))
    (".ox-todo-badge"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (flex . "0 0 auto") (min-height . "22px") (height . "22px")
     (padding . "0 7px") (line-height . "1") (white-space . "nowrap")
     (border-radius . "4px") (border . "1px solid var(--border)")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-family . "var(--font-mono)") (font-size . "11px")
     (font-weight . "700") (cursor . "pointer"))
    (".ox-todo-badge[data-todo=DONE]"
     (color . "var(--success)") (border-color . "var(--success)"))
    (".ox-todo-badge[data-todo=INPROGRESS],.ox-todo-badge[data-todo=NEXT]"
     (color . "var(--accent)") (border-color . "var(--accent)"))
    (".ox-todo-badge[data-todo=BLOCKED]"
     (color . "var(--danger)") (border-color . "var(--danger)"))
    (".ox-node-title"
     (flex . "1 1 auto") (min-width . "0") (font-size . "15px")
     (font-family . "var(--font-ui)") (line-height . "1.35")
     (overflow-wrap . "anywhere"))
    (".ox-tag"
     (display . "inline-flex") (align-items . "center")
     (flex . "0 0 auto") (font-family . "var(--font-mono)")
     (font-size . "11px") (font-weight . "500") (line-height . "1.3")
     (padding . "2px 7px") (border-radius . "999px")
     (background . "var(--bg-tint)") (color . "var(--accent)")
     (border . "1px solid var(--border)")
     (letter-spacing . "0.01em") (white-space . "nowrap"))
    (".ox-tag-group"
     (display . "inline-flex") (align-items . "center") (gap . "4px")
     (margin-inline-start . "4px") (vertical-align . "middle"))
    (".ox-target-btn"
     (display . "inline-flex") (align-items . "center") (justify-content . "center")
     (flex . "0 0 auto") (min-width . "30px") (min-height . "30px")
     (width . "30px") (height . "30px") (padding . "0")
     (border-radius . "6px") (border . "1px solid transparent")
     (background . "transparent") (color . "var(--fg-muted)")
     (font-size . "15px") (line-height . "1") (cursor . "pointer")
     (transition . "background-color 120ms ease,border-color 120ms ease,color 120ms ease"))
    (".ox-target-btn:hover,.ox-target-btn:focus-visible"
     (background . "var(--bg-tint)") (border-color . "var(--accent)")
     (color . "var(--accent)"))
    (".ox-node-body"
     (padding . "4px 12px 10px 40px") (font-family . "var(--font-mono)")
     (font-size . "13px") (line-height . "1.55")
     (color . "var(--fg-main)") (white-space . "pre-wrap")
     (overflow-wrap . "anywhere"))
    (".ox-drawer"
     (padding . "6px 12px") (margin . "4px 12px 8px 40px")
     (border . "1px solid var(--border)") (border-radius . "6px")
     (background . "var(--bg-main)") (color . "var(--fg-main)")
     (font-size . "12px") (font-family . "var(--font-mono)"))
    (".ox-drawer pre"
     (background . "transparent") (border . "0") (border-radius . "0")
     (padding . "6px 0 2px") (margin . "0")
     (font-size . "12px") (line-height . "1.5")
     (white-space . "pre-wrap") (overflow-wrap . "anywhere"))
    (".ox-drawer summary"
     (cursor . "pointer") (font-weight . "600") (color . "var(--fg-muted)"))
    (".ox-drawer dl"
     (display . "grid") (grid-template-columns . "max-content minmax(0,1fr)")
     (gap . "4px 10px") (margin . "6px 0 0"))
    (".ox-drawer dt" (color . "var(--fg-muted)"))
    (".ox-drawer dd" (margin . "0") (overflow-wrap . "anywhere"))
    (".ox-form-dialog"
     (width . "min(36rem, 92vw)") (max-height . "85dvh") (padding . "0")
     (overflow . "hidden") (border . "1px solid var(--border)")
     (border-radius . "10px") (background . "var(--bg-main)")
     (color . "var(--fg-main)")
     (box-shadow . "0 18px 48px rgba(0, 0, 0, 0.22)"))
    (".ox-form-dialog::backdrop"
     (background . "rgba(17, 24, 39, 0.45)"))
    (".ox-form-dialog-inner"
     (display . "flex") (flex-direction . "column")
     (max-height . "85dvh") (overflow . "hidden"))
    (".ox-form-header"
     (display . "flex") (align-items . "center") (justify-content . "space-between")
     (gap . "12px") (flex . "0 0 auto")
     (padding . "12px 16px") (border-bottom . "1px solid var(--border)")
     (background . "var(--bg-main)"))
    (".ox-form-header h2"
     (margin . "0") (font-size . "18px") (font-weight . "600"))
    (".ox-form"
     (flex . "1 1 auto") (min-height . "0")
     (padding . "16px") (display . "flex") (flex-direction . "column")
     (gap . "14px") (overflow-y . "auto"))
    (".ox-field"
     (display . "flex") (flex-direction . "column") (gap . "5px"))
    (".ox-field label"
     (font-size . "12px") (font-weight . "600") (color . "var(--fg-muted)")
     (text-transform . "uppercase") (letter-spacing . "0.04em"))
    (".ox-field input,.ox-field select,.ox-field textarea"
     (font-family . "var(--font-ui)") (width . "100%"))
    (".ox-field textarea"
     (font-family . "var(--font-mono)") (font-size . "14px") (line-height . "1.55"))
    (".ox-form-actions"
     (display . "flex") (gap . "8px") (padding-top . "4px"))
    (".ox-sessions-list"
     (padding . "12px") (display . "flex") (flex-direction . "column")
     (gap . "8px") (overflow-y . "auto"))
    (".ox-session-card"
     (display . "flex") (flex-direction . "column") (gap . "4px")
     (padding . "12px") (border . "1px solid var(--border)")
     (border-radius . "var(--radius)") (background . "var(--bg-panel)")
     (color . "var(--fg-main)") (font-family . "var(--font-ui)")
     (text-align . "left") (cursor . "pointer")
     (transition . "background-color 120ms ease,border-color 120ms ease"))
    (".ox-session-card:hover"
     (border-color . "var(--border-strong)"))
    (".ox-session-card[aria-current=true]"
     (border-color . "var(--accent)") (background . "var(--bg-tint)"))
    (".ox-cmd-item"
     (display . "flex") (align-items . "center") (gap . "8px")
     (width . "100%") (min-height . "38px") (padding . "7px 10px")
     (border . "1px solid transparent") (border-radius . "6px")
     (background . "transparent") (color . "var(--fg-main)")
     (font-family . "var(--font-ui)") (font-size . "14px")
     (text-align . "left") (cursor . "pointer"))
    (".ox-cmd-item:hover"
     (background . "var(--bg-panel)"))
    (".ox-cmd-kind"
     (flex . "0 0 auto") (font-family . "var(--font-mono)")
     (font-size . "10px") (font-weight . "700")
     (text-transform . "uppercase") (letter-spacing . "0.04em")
     (padding . "2px 6px") (border-radius . "4px")
     (border . "1px solid var(--border)")
     (background . "var(--bg-panel)") (color . "var(--fg-muted)"))
    (".ox-cmd-label"
     (flex . "1 1 auto") (min-width . "0") (overflow . "hidden")
     (text-overflow . "ellipsis") (white-space . "nowrap"))
    (".ox-cmd-meta"
     (flex . "0 0 auto") (font-family . "var(--font-mono)")
     (font-size . "11px") (color . "var(--fg-muted)")
     (max-width . "40%") (overflow . "hidden")
     (text-overflow . "ellipsis") (white-space . "nowrap"))
    (".ox-cmd-preview-kind"
     (display . "inline-block") (font-family . "var(--font-mono)")
     (font-size . "11px") (font-weight . "700")
     (text-transform . "uppercase") (letter-spacing . "0.04em")
     (color . "var(--accent)") (margin-bottom . "6px"))
    (".ox-cmd-preview-title"
     (margin . "0 0 8px") (font-size . "16px") (font-weight . "700")
     (color . "var(--fg-main)") (overflow-wrap . "anywhere"))
    (".ox-cmd-preview-body"
     (font-family . "var(--font-mono)") (font-size . "12px")
     (line-height . "1.55") (color . "var(--fg-main)")
     (white-space . "pre-wrap") (overflow-wrap . "anywhere")
     (padding . "8px 10px") (border-radius . "6px")
     (border . "1px solid var(--border)") (background . "var(--bg-main)"))
    (".ox-cmd-preview-hint"
     (margin-top . "10px") (font-size . "12px") (color . "var(--fg-muted)"))
    ("@media (max-width: 767px)"
     (".ox-commands-menu" (display . "inline-block") (max-width . "none"))
     (".ox-tasks-search-row input,#ox-app .ox-tasks-filters .webx-chip"
      (min-height . "var(--tap-min)"))
     (".ox-recent-delete-btn" (min-height . "var(--tap-min)"))
     (".ox-commands-menu > .webx-popup-menu-list"
      (position . "absolute") (top . "auto") (bottom . "calc(100% + 6px)")
      (left . "0") (width . "min(280px, calc(100vw - 24px))")
      (box-shadow . "0 -6px 24px rgba(0,0,0,0.16)"))
     (".ox-composer .webx-btn-label,.ox-commands-menu .ox-commands-label"
      (position . "absolute") (width . "1px") (height . "1px")
      (padding . "0") (margin . "-1px") (overflow . "hidden")
      (clip . "rect(0,0,0,0)") (white-space . "nowrap") (border . "0")))
    ("@media (min-width: 768px)"
     (".ox-desktop-only" (display . "inline-flex"))
     (".ox-nav" (display . "none"))
     (".ox-workbench"
      (display . "grid") (grid-template-columns . "minmax(340px,1fr) minmax(360px,1.15fr)"))
     (".ox-pane[data-webx-panel=shell],.ox-pane[data-webx-panel=tasks]"
      (display . "flex !important") (border-right . "1px solid var(--border)"))
     (".ox-pane[data-webx-panel=sessions]"
      (position . "absolute") (top . "0") (right . "0") (bottom . "0")
      (width . "min(440px,95vw)") (z-index . "50")
      (background . "var(--bg-main)")
      (border-left . "1px solid var(--border)")
      (box-shadow . "-8px 0 24px rgba(0,0,0,0.16)")))))

(defun orgx-web-ui-command-items ()
  "Return slash-command descriptor items shared by popup menu and commander."
  '((:label "/target" :value "/target " :description "Set capture file and headline")
    (:label "/template" :value "/template " :description "Switch capture template")
    (:label "/form" :value "/form" :description "Open structured capture form")
    (:label "/undo" :value "/undo" :description "Undo last capture")
    (:label "/recent" :value "/recent" :description "List recent captures")
    (:label "/new" :value "/new" :description "Start a new capture shell")
    (:label "/clear" :value "/clear" :description "Clear shell transcript")
    (:label "/help" :value "/help" :description "Show shell commands")))

(defun orgx-web-ui-denote-prefix ()
  "Return the active `denote-web' mount prefix, or empty string."
  (orgx-web-paths-app-prefix 'denote))

(defun orgx-web-ui-agenda-prefix ()
  "Return the active `orgx-agenda' mount prefix, or empty string."
  (orgx-web-paths-app-prefix 'orgx-agenda))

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
         (denote-prefix (orgx-web-ui-denote-prefix))
         (agenda-prefix (orgx-web-ui-agenda-prefix))
         (pill (format "%s%s [%s]"
                       file-name
                       (if (string-empty-p hl) "" (concat ":" hl))
                       tpl))
         (sibling-links
          (delq nil
                (list (when (not (string-empty-p agenda-prefix))
                        `(a ((class . "webx-header-link")
                             (href . ,(concat agenda-prefix "/"))
                             (title . "Open Org Agenda"))
                            ,@(webx-control-content "◷" "Agenda")))
                      (when (not (string-empty-p denote-prefix))
                        `(a ((class . "webx-header-link")
                             (href . ,(concat denote-prefix "/"))
                             (title . "Open Denote Notes"))
                            ,@(webx-control-content "▤" "Denote")))))))
    (webx-dom-render
     (webx-dom-page
      :title "Orgx Capture"
      :full-bleed t
      :interactive-widget "resizes-content"
      :head-extra (append (webx-view-font-head) (webx-manifest-head base))
      :styles (list (webx-view-stylesheet) (orgx-web-ui-styles))
      :scripts (list (concat base "/static/capture-app.mjs"))
      :body-attrs `((data-ox-prefix . ,base)
                    (data-ox-denote-prefix . ,denote-prefix)
                    (data-ox-agenda-prefix . ,agenda-prefix))
      :body
      `(div ((id . "ox-app") (data-font . "serif") (data-controls-display . "both"))
            ,(webx-brand-header
              :logo "c."
              :wordmark "capture"
              :href (concat base "/")
              :controls
              (append
               `((div ((id . "ox-target-pill") (class . "webx-pill ox-target-pill")
                       (title . "Active capture target"))
                      ,pill))
               sibling-links
               `((button ((id . "ox-commander-trigger") (type . "button")
                          (class . "webx-btn webx-btn--secondary")
                          (aria-label . "Open command palette")
                          (title . "Switch shell, target, template, or command (Ctrl / ⌘ K)"))
                         ,@(webx-control-content "⌕" "Find")
                         (kbd ((class . "webx-keyboard-hint")) "⌘K"))
                 (button ((id . "ox-open-sessions-btn") (type . "button")
                          (class . "webx-btn webx-btn--secondary ox-desktop-only")
                          (aria-controls . "ox-sessions-pane")
                          (aria-expanded . "false")
                          (aria-label . "Capture shells")
                          (title . "Open capture shells"))
                         ,@(webx-control-content "☰" "Shells"))
                 ,(webx-display-menu :id "ox-display" :label "Display" :icon "◐")
                 (span ((id . "ox-ws-badge") (class . "webx-badge ox-ws-badge")
                        (data-state . "connecting")
                        (title . "Live sync status: connecting"))
                       "Connecting"))))
            ,(webx-tab-bar
              :id "ox-nav"
              :label "Views"
              :class "ox-nav"
              :scrollable nil
              :items '((:id "shell" :label "Shell" :active t)
                       (:id "tasks" :label "Tasks")
                       (:id "form" :label "Form")
                       (:id "sessions" :label "Shells")))
            (div ((class . "ox-workbench"))
                 (section ((class . "ox-pane") (data-webx-panel . "shell")
                           (aria-label . "Capture Shell"))
                          (div ((id . "ox-transcript") (class . "ox-transcript")
                                (role . "log") (aria-live . "polite"))
                               "")
                          (div ((id . "ox-completions") (class . "ox-completions")
                                (aria-label . "Slash command completions"))
                               "")
                          (form ((id . "ox-shell-form") (class . "ox-composer")
                                 (autocomplete . "off"))
                                ,(webx-popup-menu
                                  :id "ox-commands-menu"
                                  :label "Cmds"
                                  :class "ox-commands-menu"
                                  :menu-label "Quick commands"
                                  :trigger-class "ox-commands-trigger"
                                  :items (orgx-web-ui-command-items))
                                (input ((id . "ox-shell-input") (type . "search")
                                        (autocomplete . "off")
                                        (enterkeyhint . "send")
                                        (placeholder . "Capture task, title; body, or /command")))
                                (button ((id . "ox-open-form-btn") (type . "button")
                                         (class . "webx-btn webx-btn--secondary")
                                         (aria-label . "Open capture form")
                                         (title . "Open capture form (;)"))
                                        ,@(webx-control-content "✎" "Form"))
                                (button ((type . "submit")
                                         (class . "webx-btn")
                                         (aria-label . "Send"))
                                        ,@(webx-control-content "↵" "Send"))))
                 (section ((class . "ox-pane") (data-webx-panel . "tasks")
                           (hidden . "hidden") (aria-label . "Task Explorer"))
                          (div ((class . "ox-tasks-toolbar"))
                               (div ((class . "ox-tasks-search-row"))
                                    (input ((id . "ox-task-search") (type . "search")
                                            (enterkeyhint . "search")
                                            (title . "Type to filter, press Enter to sync")
                                            (placeholder . "Filter headings, TODOs, #tags..."))))
                               (div ((class . "ox-tasks-filters"))
                                    ,(webx-chip-group
                                      :id "ox-task-filters"
                                      :label "Task filters"
                                      :active "all"
                                      :items '((:value "all" :label "All")
                                               (:value "TODO" :label "TODO")
                                               (:value "INPROGRESS" :label "INPROGRESS")
                                               (:value "captured" :label "Session Captures")))
                                    (button ((id . "ox-hide-done") (type . "button")
                                             (class . "webx-chip")
                                             (aria-pressed . "false")
                                             (title . "Hide DONE and cancelled tasks"))
                                            "Hide DONE")))
                          (details ((id . "ox-recent-panel") (class . "ox-recent-panel")
                                    (hidden . "hidden"))
                                   (summary ((id . "ox-recent-summary")) "Recent captures")
                                   (ul ((id . "ox-recent-list") (class . "ox-recent-list")) ""))
                          (div ((id . "ox-tasks-tree") (class . "ox-tasks-tree"))
                               ""))
                 (section ((id . "ox-sessions-pane") (class . "ox-pane")
                           (data-webx-panel . "sessions")
                           (hidden . "hidden") (aria-label . "Capture Sessions"))
                          (div ((class . "ox-sessions-toolbar"))
                               (button ((id . "ox-new-session") (type . "button")
                                        (class . "webx-btn"))
                                       ,@(webx-control-content "+" "New Capture Shell"))
                               (button ((id . "ox-sessions-close") (type . "button")
                                        (class . "webx-btn webx-btn--secondary ox-desktop-only")
                                        (aria-label . "Close capture shells"))
                                       "Close"))
                          (div ((id . "ox-sessions-list") (class . "ox-sessions-list"))
                               "")))
            (dialog ((id . "ox-form-dialog") (class . "ox-form-dialog")
                     (aria-labelledby . "ox-form-dialog-title"))
                    (div ((class . "ox-form-dialog-inner"))
                         (div ((class . "ox-form-header"))
                              (h2 ((id . "ox-form-dialog-title")) "Capture Entry")
                              (button ((id . "ox-form-close") (type . "button")
                                       (class . "webx-command-close")
                                       (aria-label . "Close capture form")
                                       (title . "Close (Esc)"))
                                      "×"))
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
                                            ,@(webx-control-content "↵" "Capture"))
                                    (button ((id . "ox-form-cancel") (type . "button")
                                             (class . "webx-btn webx-btn--secondary"))
                                            "Cancel"))
                               (div ((id . "ox-form-status") (role . "status")) ""))))
            ,(webx-command-menu
              :id "ox-commander"
              :title "Switch shell, target, template, or command..."
              :search-label "Capture command palette"
              :preview t))))))

(provide 'orgx-web-ui)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-ui.el ends here
