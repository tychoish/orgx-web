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
                          :annotation "built-in" :hasCustomFiles :false :usageCount 2 :pinned t)
                    (:key "dt" :label "Tasks <work>" :group "File-scoped" :kind "todo"
                          :annotation "todo" :hasCustomFiles t :usageCount 1 :pinned :false)]
            :defaultTabs ["a"]
            :defaultView "a"))
         (snapshot
          '(:view (:key "a" :label "Agenda" :group "Built-in" :annotation "built-in")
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
                                 :headlinePath "Ship" :title "Read [[denote:123][Spec <1>]] & [[javascript:alert(1)][bad]]"
                                 :todo "WAITING" :todoType "todo" :priority "A"
                                 :category "work" :tags ["ops"] :time "10:00"
                                 :extra "Scheduled:" :type "scheduled")])]))
         (html (orgx-web-agenda-ui-page "/agenda" catalog snapshot))
         (css (webx-css-render (orgx-web-agenda-ui-styles))))
    ;; Link-backed tab bar and GET form with explicit labels.
    (should (string-search "<nav" html))
    (should (string-search "href=\"/agenda/v/a?" html))
    (should (string-search "method=\"get\"" html))
    (should (string-search "for=\"oa-view-select\"" html))
    (should (string-search "for=\"oa-span-select\"" html))
    (should (string-search "for=\"oa-date-input\"" html))
    (should (string-search "for=\"oa-query-input\"" html))
    ;; Escaping and XSS rejection.
    (should (string-search "Tasks &lt;work&gt;" html))
    (should (string-search "Missing &lt;file&gt;.org" html))
    (should (string-search "href=\"/denote/n/123\"" html))
    (should (string-search "Spec &lt;1&gt;" html))
    (should-not (string-search "javascript:" html))
    ;; Read-only: no mutation endpoints/buttons.
    (should-not (string-search "/api/tasks/todo" html))
    (should-not (string-search "method=\"post\"" html))
    ;; Essential content lives outside <dialog>.
    (let ((dialog-pos (string-search "<dialog" html))
          (item-pos (string-search "oa-item" html)))
      (should item-pos)
      (should (or (null dialog-pos) (< item-pos dialog-pos))))
    ;; Modus tokens and mobile safety.
    (should (string-search "var(--warning)" css))
    (should (string-search "safe-area-inset-bottom" css))
    (should (string-search "var(--tap-min" css))))

(ert-deftest test-orgx-web-agenda-ui-empty-state ()
  (let* ((catalog '(:views [(:key "a" :label "Agenda" :group "Built-in" :pinned t)]
                    :defaultTabs ["a"] :defaultView "a"))
         (snapshot '(:view (:key "a" :label "Agenda") :span "day" :startDate "2026-12-30"
                     :query "nope" :totalCount 0 :sections [] :warnings []))
         (html (orgx-web-agenda-ui-page "/agenda" catalog snapshot)))
    (should (string-search "webx-empty-state" html))
    (should (string-search "No matching agenda items" html))))

(provide 'test-orgx-web-agenda-ui)
;;; test-orgx-web-agenda-ui.el ends here
