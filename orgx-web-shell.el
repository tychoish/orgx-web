;;; orgx-web-shell.el --- WebSocket bridge for orgx-capture-shell -*- lexical-binding: t; -*-

;; Author: sam kleinman <sam@tychoish.com>
;; URL: https://github.com/tychoish/orgx-web
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:
;; Bridges live `orgx-capture-shell-mode' buffers onto `webx-shell'
;; WebSocket sessions without minibuffer prompts or Emacs window focus
;; changes.  Adopts existing Emacs `*orgx-capture-shell*' buffers and
;; creates new ones headlessly via `orgx-capture-shell--init-buffer'.

;;; Code:

(require 'cl-lib)
(require 'map)
(require 'seq)
(require 'subr-x)
(require 'logx)
(require 'orgx-capture-shell)
(require 'orgx-web-paths)
(require 'orgx-web-tasks)
(require 'webx-server)
(require 'webx-shell)

(defvar orgx-web-task-files)

(declare-function denote-directory-files "denote")
(declare-function denote-retrieve-filename-title "denote")
(declare-function denote-retrieve-filename-identifier "denote")

(defvar orgx-web-shell--controller nil
  "Active `webx-shell' controller managed by `orgx-web-shell'.")

(defvar orgx-web-shell--session-buffers (make-hash-table :test #'equal)
  "Map from `webx-shell' session ID to live `orgx-capture-shell-mode' buffer.")

(defvar orgx-web-shell--buffer-sessions (make-hash-table :test #'eq)
  "Map from live `orgx-capture-shell-mode' buffer to `webx-shell' session ID.")

(defvar orgx-web-shell--recent-files nil
  "List of recently targeted/captured Org file paths.")

(defvar orgx-web-shell--next-id 0
  "Monotonic session identifier counter.")

(defvar orgx-web-shell--attached-hub nil
  "Currently attached `webx-ws-hub', if any.")

(defun orgx-web-shell--record-file (file)
  "Remember FILE in `orgx-web-shell--recent-files'."
  (when (and (stringp file) (not (string-empty-p file)))
    (let ((exp (expand-file-name file)))
      (setq orgx-web-shell--recent-files
            (cons exp (delete exp orgx-web-shell--recent-files))))))

(defun orgx-web-shell--template-string (tpl)
  "Format template value TPL (symbol or string) as a string."
  (cond
   ((symbolp tpl) (symbol-name tpl))
   ((stringp tpl) tpl)
   (t "task")))

(defun orgx-web-shell--session-prompt (buf &optional status)
  "Return clean prompt string for capture shell BUF and STATUS."
  (with-current-buffer buf
    (substring-no-properties (orgx-capture-shell--prompt-string status))))

(defun orgx-web-shell--session-meta (buf)
  "Return JSON-encodable metadata plist describing shell BUF."
  (with-current-buffer buf
    (list :file (or orgx-capture-shell-current-file "")
          :fileName (if orgx-capture-shell-current-file
                        (file-name-nondirectory orgx-capture-shell-current-file)
                      "none")
          :headline (or orgx-capture-shell-current-headline "")
          :template (orgx-web-shell--template-string
                     orgx-capture-shell-current-template)
          :recentCount (length orgx-capture-shell-undo-ring))))

(defun orgx-web-shell--session-summary (sid buf &optional session)
  "Return summary plist for session SID backed by BUF and optional SESSION."
  (let ((meta (orgx-web-shell--session-meta buf)))
    (list :id sid
          :title (buffer-name buf)
          :prompt (if session
                      (webx-shell-session-prompt session)
                    (orgx-web-shell--session-prompt buf))
          :status (if session (webx-shell-session-status session) "ready")
          :count (if session (length (webx-shell-session-transcript session)) 0)
          :file (plist-get meta :file)
          :fileName (plist-get meta :fileName)
          :headline (plist-get meta :headline)
          :template (plist-get meta :template)
          :recentCount (plist-get meta :recentCount))))

(defun orgx-web-shell--ensure-session-for-buffer (shell buf)
  "Ensure live capture-shell BUF is registered as a session in SHELL."
  (let ((existing (map-elt orgx-web-shell--buffer-sessions buf)))
    (if (and existing (webx-shell-get-session shell existing))
        existing
      (let* ((sid (format "orgx-%d" (cl-incf orgx-web-shell--next-id)))
             (prompt (orgx-web-shell--session-prompt buf))
             (session (webx-shell-create-session
                       shell :id sid :title (buffer-name buf) :prompt prompt)))
        (setf (map-elt orgx-web-shell--session-buffers sid) buf)
        (setf (map-elt orgx-web-shell--buffer-sessions buf) sid)
        (setf (webx-shell-session-meta session)
              (orgx-web-shell--session-meta buf))
        sid))))

(defun orgx-web-shell--prune-dead-buffers (shell)
  "Drop SHELL session mappings whose backing Emacs buffers were killed."
  (let ((dead nil))
    (map-do (lambda (sid buf)
              (unless (buffer-live-p buf)
                (push (cons sid buf) dead)))
            orgx-web-shell--session-buffers)
    (dolist (pair dead)
      (map-delete orgx-web-shell--session-buffers (car pair))
      (map-delete orgx-web-shell--buffer-sessions (cdr pair))
      (map-delete (webx-shell-sessions shell) (car pair)))))

(defun orgx-web-shell--sync-live-buffers (shell)
  "Adopt any live `orgx-capture-shell-mode' buffers into SHELL."
  (orgx-web-shell--prune-dead-buffers shell)
  (dolist (buf (orgx-capture-shell--buffers))
    (orgx-web-shell--ensure-session-for-buffer shell buf))
  (when (and (null (webx-shell-active-session-id shell))
             (> (map-length (webx-shell-sessions shell)) 0))
    (let ((first (car (map-keys (webx-shell-sessions shell)))))
      (setf (webx-shell-active-session-id shell) first))))

(cl-defun orgx-web-shell-new-buffer (&key file headline template)
  "Create and initialize a new `orgx-capture-shell-mode' buffer headlessly.
Optional FILE, HEADLINE, and TEMPLATE configure the initial context.
Never displays the buffer or changes Emacs window layout."
  (let ((buf (generate-new-buffer orgx-capture-shell-buffer-name)))
    (orgx-capture-shell--init-buffer
     buf :file file :headline headline :template template)
    (with-current-buffer buf
      (when orgx-capture-shell-current-file
        (orgx-web-shell--record-file orgx-capture-shell-current-file)))
    buf))

(defun orgx-web-shell--resolve-buffer (shell session-id)
  "Return live buffer backing SESSION-ID in SHELL, creating one if needed."
  (orgx-web-shell--sync-live-buffers shell)
  (let ((buf (and session-id (map-elt orgx-web-shell--session-buffers session-id))))
    (unless (buffer-live-p buf)
      (setq buf (or (car (orgx-capture-shell--buffers))
                    (orgx-web-shell-new-buffer)))
      (let ((sid (orgx-web-shell--ensure-session-for-buffer shell buf)))
        (unless (webx-shell-active-session-id shell)
          (setf (webx-shell-active-session-id shell) sid))))
    buf))

(defun orgx-web-shell--emit-event (shell session payload)
  "Send event PAYLOAD on SESSION's topic via SHELL's hub when attached."
  (webx-shell-broadcast shell (webx-shell-session-id session) payload))

(defun orgx-web-shell--sync-session-state (shell session buf &optional status)
  "Refresh SESSION metadata and prompt in SHELL from BUF and STATUS."
  (let* ((meta (orgx-web-shell--session-meta buf))
         (prompt (orgx-web-shell--session-prompt buf status))
         (status-str (pcase status
                       ('error "error")
                       ('success "ready")
                       (_ "ready"))))
    (setf (webx-shell-session-title session) (buffer-name buf))
    (setf (webx-shell-session-prompt session) prompt)
    (setf (webx-shell-session-status session) status-str)
    (setf (webx-shell-session-meta session) meta)
    (when (and (plist-get meta :file)
               (not (string-empty-p (plist-get meta :file))))
      (orgx-web-shell--record-file (plist-get meta :file)))
    (orgx-web-shell--emit-event
     shell session
     (list :type "shell:state"
           :session (webx-shell-session-id session)
           :summary (orgx-web-shell--session-summary
                     (webx-shell-session-id session) buf session)))))

(defun orgx-web-shell--denote-candidates ()
  "Return Denote note candidate plists when Denote is available."
  (when (fboundp 'denote-directory-files)
    (seq-map
     (lambda (path)
       (let ((id (if (fboundp 'denote-retrieve-filename-identifier)
                     (or (denote-retrieve-filename-identifier path) "")
                   ""))
             (title (if (fboundp 'denote-retrieve-filename-title)
                        (or (denote-retrieve-filename-title path)
                            (file-name-nondirectory path))
                      (file-name-nondirectory path))))
         (list :value (file-name-nondirectory path)
               :path path
               :id id
               :title title
               :annotation (format "[%s] %s" id title))))
     (denote-directory-files))))

(defun orgx-web-shell--handle-denote-command (shell session buf args)
  "Handle `/denote ARGS' headlessly on BUF in SHELL and SESSION."
  (if (not (fboundp 'denote-directory-files))
      (progn
        (orgx-web-shell--sync-session-state shell session buf 'error)
        "Denote is not available.")
    (let* ((trimmed (string-trim (or args "")))
           (files (denote-directory-files)))
      (if (string-empty-p trimmed)
          (let ((cands (orgx-web-shell--denote-candidates)))
            (orgx-web-shell--emit-event
             shell session
             (list :type "shell:completions"
                   :session (webx-shell-session-id session)
                   :prefix "/denote "
                   :candidates (vconcat (seq-map (lambda (c) (plist-get c :value)) cands))))
            (format "Pass a Denote filename or ID: /denote <note> (%d notes available)."
                    (length cands)))
        (if-let* ((full (seq-find
                         (lambda (f)
                           (or (string-equal (file-name-nondirectory f) trimmed)
                               (string-prefix-p trimmed (file-name-nondirectory f))))
                         files)))
            (with-current-buffer buf
              (orgx-capture-shell--set-target full nil)
              (orgx-capture-shell--rename-buffer)
              (orgx-web-shell--sync-session-state shell session buf 'success)
              (format "Target set to denote note: %s" (file-name-nondirectory full)))
          (orgx-web-shell--sync-session-state shell session buf 'error)
          (format "No denote note matching: %s" trimmed))))))

(defun orgx-web-shell--split-title-body (text)
  "Split TEXT on the first unescaped `;' into (TITLE . BODY)."
  (let ((unescaped (orgx-capture-shell--unescape-trigger text)))
    (if (string-match ";[ \t]*\\([^\n]+\\)" unescaped)
        (cons (string-trim (substring unescaped 0 (match-beginning 0)))
              (string-trim (substring unescaped (match-beginning 1))))
      (cons unescaped nil))))

(defun orgx-web-shell--template-interactive-p (template)
  "Return non-nil if TEMPLATE expands interactive Org capture prompts."
  (when-let* ((entry (orgx-capture-shell--find-template template))
              (raw (nth 4 entry))
              ((stringp raw)))
    (and (string-search "%^" raw) t)))

(defun orgx-web-shell--handle-slash (shell session buf trimmed)
  "Execute slash command TRIMMED on BUF within SHELL/SESSION headlessly."
  (let* ((parts (split-string (string-remove-prefix "/" trimmed) "[ \t]+" t))
         (verb (downcase (or (car parts) "")))
         (args (string-join (cdr parts) " ")))
    (pcase verb
      ("form"
       (let ((meta (orgx-web-shell--session-meta buf)))
         (orgx-web-shell--emit-event
          shell session
          (list :type "form:open"
                :session (webx-shell-session-id session)
                :title (string-trim args)
                :file (plist-get meta :file)
                :headline (plist-get meta :headline)
                :template (plist-get meta :template)))
         "Opened capture form."))
      ("denote"
       (orgx-web-shell--handle-denote-command shell session buf args))
      ("new"
       (let* ((spec (unless (string-empty-p (string-trim args))
                      (orgx-capture-shell--parse-target-spec args)))
              (err (and spec (plist-get spec :error))))
         (if err
             (progn
               (orgx-web-shell--sync-session-state shell session buf 'error)
               err)
           (let* ((new-buf (orgx-web-shell-new-buffer
                            :file (and spec (plist-get spec :file))
                            :headline (when (and spec (plist-get spec :has-headline))
                                        (or (plist-get spec :headline) ""))))
                  (new-sid (orgx-web-shell--ensure-session-for-buffer shell new-buf)))
             (setf (webx-shell-active-session-id shell) new-sid)
             (orgx-web-shell--emit-event
              shell session
              (list :type "shell:sessions"
                    :active new-sid
                    :sessions (vconcat (webx-shell-list-sessions shell))))
             (format "Opened new capture shell: %s (%s)" (buffer-name new-buf) new-sid)))))
      ((or "switch" "shells")
       (let ((needle (string-trim args)))
         (if (string-empty-p needle)
             (let ((items (webx-shell-list-sessions shell)))
               (orgx-web-shell--emit-event
                shell session
                (list :type "shell:sessions"
                      :active (webx-shell-active-session-id shell)
                      :sessions (vconcat items)))
               (mapconcat (lambda (s)
                            (format "- %s (%s)" (plist-get s :title) (plist-get s :id)))
                          items "\n"))
           (if-let* ((target (seq-find
                              (lambda (b)
                                (or (string-search needle (buffer-name b))
                                    (equal needle (map-elt orgx-web-shell--buffer-sessions b))))
                              (orgx-capture-shell--buffers))))
               (let ((sid (orgx-web-shell--ensure-session-for-buffer shell target)))
                 (setf (webx-shell-active-session-id shell) sid)
                 (orgx-web-shell--emit-event
                  shell session
                  (list :type "shell:switched"
                        :session (orgx-web-shell--session-summary
                                  sid target (webx-shell-get-session shell sid))
                        :transcript (vconcat
                                     (webx-shell-session-transcript
                                      (webx-shell-get-session shell sid)))))
                 (format "Switched to capture shell: %s" (buffer-name target)))
             (orgx-web-shell--sync-session-state shell session buf 'error)
             (format "No capture shell matching: %s" needle)))))
      ((or "escape" "capture")
       "Standard org-capture requires an Emacs frame; use /form in the browser.")
      ("clear"
       (webx-shell-clear-session shell (webx-shell-session-id session))
       nil)
      (_
       (let* ((orgx-capture-shell--status 'ready)
              (undo-file (when (equal verb "undo")
                           (with-current-buffer buf
                             (car-safe (car-safe orgx-capture-shell-undo-ring)))))
              (out (with-current-buffer buf
                     (let ((res (orgx-capture-shell--execute-slash-command trimmed)))
                       (orgx-capture-shell--rename-buffer)
                       res)))
              (final-status orgx-capture-shell--status))
         (orgx-web-shell--sync-session-state shell session buf final-status)
         (when (and (equal verb "undo")
                    (not orgx-web-tasks--hooks-installed))
           (orgx-web-tasks-invalidate undo-file t))
         (or out ""))))))

(defun orgx-web-shell--on-submit (session input shell)
  "Handle submitted INPUT for SESSION in SHELL."
  (let* ((sid (webx-shell-session-id session))
         (buf (orgx-web-shell--resolve-buffer shell sid))
         (trimmed (string-trim (or input ""))))
    (cond
     ((string-empty-p trimmed) nil)
     ((string-prefix-p "/" trimmed)
      (orgx-web-shell--handle-slash shell session buf trimmed))
     ((with-current-buffer buf
        (orgx-capture-shell--form-triggered-p trimmed))
      (let* ((title (string-trim
                     (string-remove-suffix
                      (or (buffer-local-value 'orgx-capture-shell-form-trigger buf) ";")
                      trimmed)))
             (meta (orgx-web-shell--session-meta buf)))
        (orgx-web-shell--emit-event
         shell session
         (list :type "form:open"
               :session sid
               :title title
               :file (plist-get meta :file)
               :headline (plist-get meta :headline)
               :template (plist-get meta :template)))
        "Opened capture form."))
     ((with-current-buffer buf
        (orgx-web-shell--template-interactive-p orgx-capture-shell-current-template))
      (let* ((pair (with-current-buffer buf
                     (orgx-web-shell--split-title-body trimmed)))
             (meta (orgx-web-shell--session-meta buf)))
        (orgx-web-shell--emit-event
         shell session
         (list :type "form:open"
               :session sid
               :title (car pair)
               :body (or (cdr pair) "")
               :file (plist-get meta :file)
               :headline (plist-get meta :headline)
               :template (plist-get meta :template)
               :reason "interactive-template"))
        "Template has interactive prompts; opened capture form."))
     (t
      (let* ((orgx-capture-shell--status 'ready)
             (captured
              (with-current-buffer buf
                (let ((pair (orgx-web-shell--split-title-body trimmed)))
                  (unless orgx-capture-shell-current-file
                    (let ((res (orgx-capture-shell--resolve-target)))
                      (orgx-capture-shell--set-target (car res) (cdr res))))
                  (let* ((target-file orgx-capture-shell-current-file)
                         (res (orgx-capture-shell--capture
                               (car pair) :body (cdr pair))))
                    (orgx-capture-shell--rename-buffer)
                    (orgx-web-tasks-record-capture target-file (car pair))
                    (orgx-web-shell--record-file target-file)
                    (cons target-file res)))))
             (target-file (car captured))
             (msg (cdr captured))
             (status orgx-capture-shell--status))
        (orgx-web-shell--sync-session-state shell session buf status)
        (unless orgx-web-tasks--hooks-installed
          (orgx-web-tasks-invalidate target-file t))
        (logx-info :cat 'orgx-web :msg "Captured entry via shell"
                   :session sid :status status)
        msg)))))

(defun orgx-web-shell--on-complete (session prefix shell)
  "Return completion candidates for PREFIX in SESSION of SHELL."
  (let* ((sid (webx-shell-session-id session))
         (buf (orgx-web-shell--resolve-buffer shell sid))
         (text (or prefix "")))
    (cond
     ((string-match "\\`/\\S-*\\'" text)
      (seq-filter (lambda (cmd) (string-prefix-p text cmd))
                  orgx-capture-shell-commands))
     ((string-match "\\`/\\(?:template\\|tpl\\)[ \t]+\\(\\S-*\\)\\'" text)
      (let ((arg (match-string 1 text)))
        (seq-map (lambda (k) (concat "/template " k))
                 (seq-filter (lambda (k) (string-prefix-p arg k))
                             (orgx-capture-shell--template-keys)))))
     ((string-match "\\`/\\(?:switch\\|shells\\)[ \t]+\\(.*\\)\\'" text)
      (let ((arg (match-string 1 text)))
        (seq-map (lambda (b) (concat "/switch " (buffer-name b)))
                 (seq-filter (lambda (b)
                               (string-search arg (buffer-name b)))
                             (orgx-capture-shell--buffers)))))
     ((string-match "\\`/denote[ \t]+\\(.*\\)\\'" text)
      (when (fboundp 'denote-directory-files)
        (let ((arg (downcase (match-string 1 text))))
          (seq-map (lambda (name) (concat "/denote " name))
                   (seq-filter (lambda (name)
                                 (string-search arg (downcase name)))
                               (seq-map #'file-name-nondirectory
                                        (denote-directory-files)))))))
     ((string-match "\\`/\\(?:target\\|t\\|new\\)[ \t]+\\(.*\\)\\'" text)
      (let* ((arg (match-string 1 text))
             (verb (car (split-string text "[ \t]+" t)))
             (colon (string-search ":" arg)))
        (with-current-buffer buf
          (if colon
              (let* ((file (expand-file-name (substring arg 0 colon)))
                     (hl-prefix (substring arg (1+ colon))))
                (seq-map (lambda (h) (format "%s %s:%s" verb file h))
                         (seq-filter (lambda (h)
                                       (string-prefix-p hl-prefix h))
                                     (or (orgx-capture-shell--headline-paths file)
                                         nil))))
            (let ((known (orgx-web-shell-active-files)))
              (seq-map (lambda (f) (format "%s %s" verb f))
                       (seq-filter (lambda (f)
                                     (string-search (downcase arg) (downcase f)))
                                   known)))))))
     (t
      (with-current-buffer buf
        (seq-filter (lambda (cmd) (string-prefix-p text cmd))
                    orgx-capture-shell-commands))))))

(defun orgx-web-shell--on-list-sessions (shell)
  "Return summary plists for all live capture shell sessions in SHELL."
  (orgx-web-shell--sync-live-buffers shell)
  (let ((items nil))
    (map-do (lambda (sid buf)
              (when (buffer-live-p buf)
                (push (orgx-web-shell--session-summary
                       sid buf (webx-shell-get-session shell sid))
                      items)))
            orgx-web-shell--session-buffers)
    (nreverse items)))

(defun orgx-web-shell--on-create (title shell)
  "Create a new headless capture shell buffer for TITLE in SHELL."
  (let* ((buf (orgx-web-shell-new-buffer))
         (sid (orgx-web-shell--ensure-session-for-buffer shell buf))
         (session (webx-shell-get-session shell sid)))
    (when (and title (not (string-empty-p (string-trim title))))
      (setf (webx-shell-session-title session) title))
    (orgx-web-shell--sync-session-state shell session buf)
    session))

(defun orgx-web-shell-create (&optional hub)
  "Create a fresh `webx-shell' controller bridged to `orgx-capture-shell'.
When HUB is non-nil, attach it for WebSocket broadcasts."
  (clrhash orgx-web-shell--session-buffers)
  (clrhash orgx-web-shell--buffer-sessions)
  (let ((shell (webx-shell-create
                :name "orgx-capture"
                :hub hub
                :on-submit #'orgx-web-shell--on-submit
                :on-complete #'orgx-web-shell--on-complete
                :on-list-sessions #'orgx-web-shell--on-list-sessions
                :on-create #'orgx-web-shell--on-create)))
    (orgx-web-shell--sync-live-buffers shell)
    shell))

(defun orgx-web-shell-ensure-controller ()
  "Return the active `webx-shell' controller, creating it if absent."
  (unless orgx-web-shell--controller
    (setq orgx-web-shell--controller
          (orgx-web-shell-create orgx-web-shell--attached-hub)))
  orgx-web-shell--controller)

(defun orgx-web-shell-attach-hub (hub)
  "Attach HUB to `orgx-web-shell--controller'."
  (setq orgx-web-shell--attached-hub hub)
  (let ((shell (orgx-web-shell-ensure-controller)))
    (if hub
        (webx-shell-attach-hub shell hub)
      (webx-shell-detach-hub shell))
    shell))

(defun orgx-web-shell-detach-hub ()
  "Detach the current WebSocket hub from `orgx-web-shell--controller'."
  (setq orgx-web-shell--attached-hub nil)
  (when orgx-web-shell--controller
    (webx-shell-detach-hub orgx-web-shell--controller)))

(defun orgx-web-shell-handle-ws (client text hub)
  "Handle WebSocket frame TEXT from CLIENT on HUB."
  (let ((shell (orgx-web-shell-ensure-controller)))
    (when (and hub (not (eq (webx-shell-hub shell) hub)))
      (setf (webx-shell-hub shell) hub))
    (webx-shell-handle-message shell client text hub)))

(defun orgx-web-shell-templates ()
  "Return JSON-encodable list of available capture templates."
  (vconcat
   (seq-map (lambda (item)
              (let ((label (nth 0 item))
                    (val (nth 1 item))
                    (ann (nth 2 item))
                    (grp (nth 3 item)))
                (list :label label
                      :value (orgx-web-shell--template-string val)
                      :annotation (or ann "")
                      :group (or grp "Other"))))
            (orgx-capture-shell--available-templates))))

(defun orgx-web-shell-headlines (file)
  "Return vector of outline heading paths in FILE."
  (vconcat (or (and file (orgx-capture-shell--headline-paths file)) nil)))

(defun orgx-web-shell-sessions ()
  "Return JSON-encodable vector of active capture shell sessions."
  (let ((shell (orgx-web-shell-ensure-controller)))
    (vconcat (webx-shell-list-sessions shell))))

(defun orgx-web-shell-active-context (&optional session-id)
  "Return plist (:session :file :headline :template :buffer) for SESSION-ID."
  (let* ((shell (orgx-web-shell-ensure-controller))
         (norm-sid (and (stringp session-id)
                        (not (string-empty-p session-id))
                        session-id))
         (sid (or norm-sid (webx-shell-active-session-id shell)))
         (buf (orgx-web-shell--resolve-buffer shell sid))
         (resolved-sid (or (map-elt orgx-web-shell--buffer-sessions buf) sid))
         (meta (orgx-web-shell--session-meta buf)))
    (list :session resolved-sid
          :buffer buf
          :file (plist-get meta :file)
          :headline (plist-get meta :headline)
          :template (plist-get meta :template))))

(defun orgx-web-shell-active-files (&optional session-id include-agenda)
  "Return deduplicated list of Org files relevant to SESSION-ID.
Includes active shell target file, `orgx-web-task-files', default
resolved target file, and recently captured files.  When
INCLUDE-AGENDA is non-nil, append variable `org-agenda-files'."
  (let* ((ctx (orgx-web-shell-active-context session-id))
         (active (plist-get ctx :file))
         (default-target (ignore-errors (car (orgx-capture-shell--resolve-target))))
         (configured (and (boundp 'orgx-web-task-files) orgx-web-task-files))
         (agenda (when (and include-agenda (boundp 'org-agenda-files)
                            (listp org-agenda-files))
                   org-agenda-files))
         (all (append (when (and active (not (string-empty-p active)))
                        (list active))
                      configured
                      (when default-target (list default-target))
                      orgx-web-shell--recent-files
                      agenda)))
    (orgx-web-tasks--readable-files all)))

(defun orgx-web-shell--allowed-roots ()
  "Return list of existing allowed Org directory roots."
  (orgx-web-paths-allowed-roots))

(defun orgx-web-shell-validate-org-path (path)
  "Validate that PATH is an allowed `.org' file and return its true path.
Delegates to `orgx-web-paths-validate-org-path' with active shell files."
  (orgx-web-paths-validate-org-path path (orgx-web-shell-active-files)))

(defun orgx-web-shell-recent (&optional session-id)
  "Return vector of recent capture records for SESSION-ID."
  (let* ((ctx (orgx-web-shell-active-context session-id))
         (buf (plist-get ctx :buffer)))
    (with-current-buffer buf
      (vconcat
       (seq-map-indexed
        (lambda (rec idx)
          (let* ((file (nth 0 rec))
                 (pos (nth 1 rec))
                 (text (string-trim (or (nth 2 rec) "")))
                 (first (or (car (split-string text "\n" t)) text)))
            (list :index idx
                  :file file
                  :fileName (file-name-nondirectory file)
                  :pos pos
                  :title first
                  :text text)))
        orgx-capture-shell-undo-ring)))))

(defun orgx-web-shell--delete-undo-record (rec)
  "Remove captured entry REC from its Org file when still present.
Returns non-nil when text was deleted from disk."
  (let* ((file (nth 0 rec))
         (pos (nth 1 rec))
         (text (nth 2 rec))
         (marker (nth 3 rec))
         (expanded (and (stringp file) (expand-file-name file))))
    (when (and expanded (file-readable-p expanded))
      (let ((already-open (get-file-buffer expanded)))
        (when (and already-open (buffer-modified-p already-open))
          (user-error "Buffer has unsaved edits: %s" expanded))
        (when (and already-open (not (verify-visited-file-modtime already-open)))
          (with-current-buffer already-open
            (revert-buffer t t t)))
        (let* ((buf (or already-open (find-file-noselect expanded t)))
               (opened-here (not already-open))
               (deleted nil))
          (unwind-protect
              (with-current-buffer buf
                (save-excursion
                  (org-with-wide-buffer
                   (let* ((anchor (if (and (markerp marker)
                                           (eq (marker-buffer marker) buf)
                                           (marker-position marker))
                                      (marker-position marker)
                                    pos))
                          (len (+ (length text) 1)))
                     (goto-char (min anchor (point-max)))
                     (cond
                      ((search-forward text (min (point-max) (+ (point) (* len 2))) t)
                       (delete-region (match-beginning 0)
                                      (min (point-max) (+ (match-end 0) 1)))
                       (setq deleted t))
                      (t
                       (goto-char (max (point-min) (- anchor (* len 2))))
                       (when (search-forward text (min (point-max) (+ anchor len)) t)
                         (delete-region (match-beginning 0)
                                        (min (point-max) (+ (match-end 0) 1)))
                         (setq deleted t))))
                     (when deleted
                       (save-buffer))))))
            (when (and opened-here (buffer-live-p buf))
              (with-current-buffer buf (set-buffer-modified-p nil))
              (kill-buffer buf)))
          deleted)))))

(cl-defun orgx-web-shell-delete-recent (index &key session-id file pos)
  "Delete entry at INDEX from SESSION-ID's recent capture undo ring.
Optional FILE and POS guard against stale ring indices."
  (let* ((shell (orgx-web-shell-ensure-controller))
         (ctx (orgx-web-shell-active-context session-id))
         (sid (plist-get ctx :session))
         (buf (plist-get ctx :buffer))
         (session (webx-shell-get-session shell sid)))
    (unless (and (integerp index) (>= index 0))
      (user-error "Invalid recent entry index: %S" index))
    (let* ((ring (with-current-buffer buf orgx-capture-shell-undo-ring))
           (rec (nth index ring)))
      (unless rec
        (user-error "Recent entry index out of range: %d" index))
      (let* ((rec-file (expand-file-name (nth 0 rec)))
             (rec-pos (nth 1 rec))
             (rec-text (string-trim (or (nth 2 rec) "")))
             (rec-marker (nth 3 rec)))
        (when (and file (not (equal (expand-file-name file) rec-file)))
          (user-error "Recent entry changed; refresh and try again"))
        (when (and (integerp pos) (/= pos rec-pos))
          (user-error "Recent entry changed; refresh and try again"))
        (let* ((deleted (orgx-web-shell--delete-undo-record rec))
               (msg (if deleted
                        (format "Deleted recent capture: \"%s\" from %s"
                                rec-text (file-name-nondirectory rec-file))
                      (format "Recent entry already absent; removed \"%s\" from recent list."
                              rec-text))))
          (when (markerp rec-marker)
            (set-marker rec-marker nil))
          (with-current-buffer buf
            (setq-local orgx-capture-shell-undo-ring
                        (let ((new-ring nil) (i 0))
                          (dolist (item orgx-capture-shell-undo-ring)
                            (unless (= i index)
                              (push item new-ring))
                            (setq i (1+ i)))
                          (nreverse new-ring))))
          (when session
            (orgx-web-shell--sync-session-state shell session buf 'success)
            (webx-shell-append-output shell sid msg :kind "output" :status "ready"))
          (when (and deleted (not orgx-web-tasks--hooks-installed))
            (orgx-web-tasks-invalidate rec-file t))
          (list :ok t
                :index index
                :deletedFromFile (if deleted t :false)
                :file rec-file
                :message msg
                :session sid))))))

(defun orgx-web-shell-undo (&optional session-id)
  "Undo the last capture in SESSION-ID's shell buffer."
  (let* ((shell (orgx-web-shell-ensure-controller))
         (ctx (orgx-web-shell-active-context session-id))
         (sid (plist-get ctx :session))
         (buf (plist-get ctx :buffer))
         (session (webx-shell-get-session shell sid))
         (undo-file (with-current-buffer buf
                      (car-safe (car-safe orgx-capture-shell-undo-ring))))
         (had-items (with-current-buffer buf
                      (and orgx-capture-shell-undo-ring t)))
         (msg (with-current-buffer buf (orgx-capture-shell--undo-last))))
    (when session
      (orgx-web-shell--sync-session-state
       shell session buf (if had-items 'success 'error))
      (webx-shell-append-output shell sid msg
                                :kind (if had-items "output" "error")
                                :status (if had-items "ready" "error")))
    (when (and had-items (not orgx-web-tasks--hooks-installed))
      (orgx-web-tasks-invalidate undo-file t))
    (list :ok (if had-items t :false)
          :message msg
          :session sid)))

(defun orgx-web-shell-commit-form (form &optional session-id)
  "Commit capture FORM plist through SESSION-ID's buffer.
FORM keys: `:title', `:body', `:template', `:file', `:headline'."
  (let* ((shell (orgx-web-shell-ensure-controller))
         (ctx (orgx-web-shell-active-context session-id))
         (sid (plist-get ctx :session))
         (buf (plist-get ctx :buffer))
         (session (webx-shell-get-session shell sid))
         (title (string-trim (or (plist-get form :title) "")))
         (raw-tpl (plist-get form :template))
         (tpl (cond
               ((or (null raw-tpl) (string-empty-p (format "%s" raw-tpl)))
                (plist-get ctx :template))
               ((symbolp raw-tpl) raw-tpl)
               ((memq (intern-soft raw-tpl) orgx-capture-shell-templates)
                (intern-soft raw-tpl))
               (t raw-tpl)))
         (file (let ((f (plist-get form :file)))
                 (if (and (stringp f) (not (string-empty-p f)))
                     (orgx-web-shell-validate-org-path f)
                   (let ((cur (plist-get ctx :file)))
                     (if (and cur (not (string-empty-p cur)))
                         cur
                       (with-current-buffer buf
                         (car (orgx-capture-shell--resolve-target))))))))
         (headline (let ((h (plist-get form :headline)))
                     (if (stringp h) h (plist-get ctx :headline))))
         (body (or (plist-get form :body) "")))
    (when (string-empty-p title)
      (user-error "Capture title cannot be empty"))
    (let ((msg (with-current-buffer buf
                 (let ((res (orgx-capture-shell--form-commit
                             (list :title title
                                   :template tpl
                                   :file file
                                   :headline headline
                                   :body body))))
                   (when file
                     (orgx-web-tasks-record-capture file title)
                     (orgx-web-shell--record-file file))
                   res))))
      (when session
        (orgx-web-shell--sync-session-state shell session buf 'success)
        (webx-shell-append-output shell sid msg :kind "output" :status "ready"))
      (unless orgx-web-tasks--hooks-installed
        (orgx-web-tasks-invalidate file t))
      (list :ok t
            :message msg
            :session sid
            :file (or file "")
            :headline (or headline "")))))

(provide 'orgx-web-shell)

;; Local Variables:
;; package-lint-main-file: "orgx-web.el"
;; End:
;;; orgx-web-shell.el ends here
