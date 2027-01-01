;;; test-orgx-web-agenda-ui.el --- ERT tests for orgx-web-agenda-ui -*- lexical-binding: t; -*-

;;; Commentary:
;; Tests HTML escaping, empty states, link-backed tabs, labeled GET form
;; controls, Denote link safety, and absence of mutation/dialog-only
;; essential content.

;;; Code:

(require 'ert)
(require 'orgx-web-agenda-ui)

(ert-deftest test-orgx-web-agenda-ui-renders-ssr-baseline-and-escapes ()
  (let* ((catalog
          '(:views [(:key "a" :label "Agenda" :group "Built-in" :kind "built-in"
                          :annotation "built-in" :hasCustomFiles :false
                          :isDateBased t :requiresQuery :false :usageCount 2 :pinned t)
                    (:key "dt" :label "Tasks <work>" :group "Denote" :kind "todo"
                          :annotation "todo" :hasCustomFiles t
                          :isDateBased :false :requiresQuery :false :usageCount 1 :pinned :false)]
            :defaultTabs ["a"]
            :defaultView "a"))
         (snapshot
          '(:view (:key "a" :label "Agenda" :group "Built-in" :annotation "built-in" :isDateBased t)
            :span "week"
            :startDate "2026-12-30"
            :query ""
            :totalCount 1
            :denotePrefix "/denote"
            :capturePrefix "/capture"
            :warnings ["Missing <file>.org"]
            :sections [(:title "Wednesday 30 Dec" :kind "date" :date "2026-12-30"
                        :isToday t :count 1
                        :items [(:id "id-1" :file "/tmp/a.org" :fileName "a.org" :pos 1
                                 :headlinePath "Ship"
                                 :title "Read [[denote:123][Spec <1> [7a8i]\u200b]] & [[javascript:alert(1)][bad]]"
                                 :todo "WAITING" :todoType "todo" :priority "A"
                                 :category "work" :tags ["ops"] :time "10:00"
                                 :extra "Scheduled:" :type "scheduled")])]))
         (html (orgx-web-agenda-ui-page "/agenda" catalog snapshot))
         (css (webx-css-render (orgx-web-agenda-ui-styles))))
    ;; Sidebar nav, filter popover, GET form with explicit labels, no redundant tab bar.
    (should (string-search "<nav" html))
    (should (string-search "href=\"/agenda/v/a?" html))
    (should (string-search "method=\"get\"" html))
    (should (string-search "for=\"oa-view-select\"" html))
    (should (string-search "for=\"oa-span-select\"" html))
    (should (string-search "for=\"oa-date-input\"" html))
    (should (string-search "for=\"oa-query-input\"" html))
    (should (string-search "for=\"oa-prio-select\"" html))
    (should-not (string-search "oa-view-tabs" html))
    (should-not (string-search "oa-pin-btn" html))
    (should (string-search "data-inspector-collapsed=\"true\"" html))
    (should (string-search "oa-capture-icon" html))
    (should (string-search "oa-file-filter-btn" html))
    (should (string-search "webx-command-preview" html))
    ;; Escaping, bracketed denote link with ZWSP, and XSS rejection.
    (should (string-search "Tasks &lt;work&gt;" html))
    (should (string-search "Missing &lt;file&gt;.org" html))
    (should (string-search "href=\"/denote/n/123\"" html))
    (should (string-search "Spec &lt;1&gt; [7a8i]" html))
    (should-not (string-search "javascript:" html))
    ;; Read-only: no mutation endpoints/buttons.
    (should-not (string-search "/api/tasks/todo" html))
    (should-not (string-search "method=\"post\"" html))
    ;; Essential content lives outside <dialog>.
    (let ((dialog-pos (string-search "<dialog" html))
          (item-pos (string-search "oa-item" html)))
      (should item-pos)
      (should (or (null dialog-pos) (< item-pos dialog-pos))))
    ;; Modus tokens, consistent control radius, wider sidebar, and mobile safety.
    (should (string-search "var(--warning)" css))
    (should (string-match-p "\\.oa-active-file-chip{[^}]*border-radius:var(--radius-control, 6px)" css))
    (should-not (string-match-p "\\.oa-active-file-chip{[^}]*border-radius:999px" css))
    (should (string-search "safe-area-inset-bottom" css))
    (should (string-search "340px" css))
    (should (string-search "var(--tap-min" css))
    ;; Toast overlay pinned lower-left, calm loading state (no inline loading bar).
    (should (string-match-p "\\.webx-toast-region{[^}]*position:fixed" css))
    (should (string-match-p "\\.webx-toast-region{[^}]*left:16px" css))
    (should (string-match-p "\\.webx-toast-region{[^}]*bottom:16px" css))
    (should (string-search "data-loading=\"false\"" html))
    (should-not (string-search "id=\"oa-loading-bar\"" html))
    (should-not (string-search "oa-loading-bar" css))
    ;; Redundant "built-in" subtitle is dropped from the active heading.
    (should-not (string-search ">built-in<" html))
    ;; Filters and date controls share the same controls bar row with visual separation.
    (should (string-search "class=\"oa-controls-bar\"" html))
    (should (string-match-p "\\.oa-date-steps{[^}]*border-inline-start:1px solid var(--border)" css))
    ;; File filter renders as an inline page+pencil SVG icon button on the right.
    (should (string-search "class=\"oa-icon-svg\"" html))
    (should (string-search "aria-label=\"Filter to a.org\"" html))
    (should (string-search "title=\"a.org\"" html))
    ;; Independent desktop pane scrolling with vertical rule matching orgx-web/denote-web.
    (should (string-match-p "\\.oa-main \\.webx-workspace-navigation{[^}]*overflow-y:auto" css))
    (should (string-match-p "\\.oa-main \\.webx-workspace-navigation{[^}]*border-right:1px solid var(--border)" css))
    (should (string-match-p "\\.oa-main \\.webx-workspace-content{[^}]*overflow-y:auto" css))
    (should-not (string-search "class=\"oa-delete-icon\"" html))
    ;; When allowMutations is enabled, render Editable badge and delete controls.
    (let* ((mut-snap (plist-put (copy-sequence snapshot) :allowMutations t))
           (mut-html (orgx-web-agenda-ui-page "/agenda" catalog mut-snap)))
      (should (string-search "data-oa-allow-mutations=\"true\"" mut-html))
      (should (string-search "Editable" mut-html))
      (should (string-search "class=\"oa-delete-icon\"" mut-html)))
    ;; Non-date-based view hides date stepping controls (desktop & mobile), keeps non-built-in
    ;; subtitle, and swaps badge to Loading… when pending without rendering an inline bar.
    (let* ((todo-snap '(:view (:key "dt" :label "Tasks" :annotation "todo" :isDateBased :false)
                        :span "week" :startDate "2026-12-30" :query ""
                        :pending t :totalCount 0 :sections [] :warnings []))
           (todo-html (orgx-web-agenda-ui-page "/agenda" catalog todo-snap)))
      (should (string-match-p
               "id=\"oa-date-steps\" class=\"oa-date-steps\" hidden\\(?:=\"hidden\"\\)?[ >]"
               todo-html))
      (should (string-match-p
               "id=\"oa-mobile-prev\" class=\"webx-btn webx-btn--secondary\"[^>]*hidden\\(?:=\"hidden\"\\)?[ >]"
               todo-html))
      (should (string-search "class=\"webx-section-subtitle\">todo<" todo-html))
      (should (string-search "data-loading=\"true\"" todo-html))
      (should (string-search "Loading…" todo-html))
      (should-not (string-search "id=\"oa-loading-bar\"" todo-html)))))

(ert-deftest test-orgx-web-agenda-ui-empty-state ()
  (let* ((catalog '(:views [(:key "a" :label "Agenda" :group "Built-in" :pinned t)]
                    :defaultTabs ["a"] :defaultView "a"))
         (snapshot '(:view (:key "a" :label "Agenda") :span "day" :startDate "2026-12-30"
                     :query "nope" :totalCount 0 :sections [] :warnings []))
         (html (orgx-web-agenda-ui-page "/agenda" catalog snapshot)))
    (should (string-search "webx-empty-state" html))
    (should (string-search "No matching agenda items" html))))

(ert-deftest test-orgx-web-agenda-ui-inline-nodes-org-parser ()
  (let ((plain (orgx-web-agenda-ui--inline-nodes
                "Visit https://example.com and [[java\tscript:alert(1)][nope]]"
                "/denote")))
    (should (seq-some (lambda (node)
                        (and (consp node) (eq (car node) 'a)
                             (equal "https://example.com" (alist-get 'href (cadr node)))))
                      plain))
    (should-not (seq-some (lambda (node)
                            (and (consp node) (eq (car node) 'a)
                                 (string-search "javascript" (or (alist-get 'href (cadr node)) ""))))
                          plain))
    (should (member "nope" plain))))

(provide 'test-orgx-web-agenda-ui)
;;; test-orgx-web-agenda-ui.el ends here
