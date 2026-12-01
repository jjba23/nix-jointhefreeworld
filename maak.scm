;; maak.scm -- the tasks of nix-jointhefreeworld

;; Copyright © Josep Bigorra <jjbigorra@gmail.com>

;; nix-jointhefreeworld is free software, released under the MIT license: you
;; may use, copy, modify, merge, publish, distribute, sublicense and sell it,
;; provided that the copyright notice and this permission notice are included in
;; all copies or substantial portions of it; see LICENSE.

;; nix-jointhefreeworld is distributed in the hope that it will be useful, but
;; WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
;; FITNESS FOR A PARTICULAR PURPOSE.  In no event shall the authors or copyright
;; holders be liable for any claim, damages or other liability arising from it.

(define-module (maak)
  #:declarative? #t
  #:use-module (ice-9 format)
  #:use-module (ice-9 popen)
  #:use-module (ice-9 string-fun)
  #:use-module (ice-9 textual-ports)
  #:use-module (srfi srfi-1)
  #:use-module (srfi srfi-13)
  #:use-module (maak maak)
  ;; A release finds a version by a pattern rather than by a
  ;; line number.
  #:use-module (ice-9 regex)
  ;; Three tasks, and every helper below private: `maak --list' is the menu, not
  ;; the implementation.
  #:export (check-updates default update version version-check sync-version 
            release))

;; ====== Maak constants ======

;; The lock the set ships.  It is the release: what a consumer of
;; `git+https://github.com/jjba23/nix-jointhefreeworld' builds is exactly the
;; revisions in here, which is why these tasks read it and not `flake.nix'.
;; flake.nix says which tag a project released at; the lock says what this
;; channel pins today, branches included.
(define lock-file
  "flake.lock")

;; The three flakes of the set.  An input is declared in exactly one of them --
;; the set's own, or one of the halves it follows -- and that is where its pin is
;; edited and its branch moved.  Searching them beats carrying a table of which
;; project belongs to which half, which would go stale the first time a project
;; is added.
(define flake-files
  '("flake.nix" "emacs/flake.nix" "guile-deps/flake.nix"))

;; The input that carries nixpkgs.  It is checked like every other pin, but
;; reported on a line of its own, left out of the count and never moved by
;; `maak update': it follows `nixos-unstable', which moves every day by design
;; and which changes the dependencies under every package, so moving it is a
;; decision of its own rather than a step of a release.
(define nixpkgs-input
  "nixpkgs")

;; Pins that are behind on purpose, and why.  A release that cannot be packaged
;; is not an update, and a check that keeps naming one teaches the reader to skim
;; the report; so the pin stays where it is and its line says why.  Each entry is
;; the input's name and the reason, printed as written.  When the reason stops
;; being true the release moves like any other and the entry goes -- which is why
;; a hold that is no longer behind is reported as stale rather than kept quiet.
;;
;; Empty today: the one entry here was `maak-el', held because the Codeberg
;; trunk's suite still expected the tasks from before `agents' was added.  The
;; project moved to GitHub and its v0.10.4 tag has that suite green, so the pin
;; is a tag again and there is nothing left to hold.  `veritas-el' was pinned to
;; a commit for a while for the same kind of reason -- its tags up to v0.2.4
;; wrote a `;;; Version:' header its own default.nix does not read -- and its
;; v0.2.7 writes the one it does, so that pin is a tag too.
(define held-pins '())

;; Nix spells enabled features longer than a task should have to explain them;
;; passing them on every call means the tasks work on a machine where flakes are
;; not enabled in nix.conf yet, and cost nothing where they are.
(define nix-argv
  (list "nix" "--extra-experimental-features" "nix-command flakes"))

;; ====== Reading what is pinned ======
;;
;; flake.lock is JSON, and this file stays an ordinary Guile module with no JSON
;; library behind it: Nix reads JSON already, so one expression over
;; `builtins.fromJSON' turns the lock into one tab separated line per input --
;; name, type, URL, ref, revision.  `nix-instantiate' rather than `nix eval'
;; because it needs no experimental features, and `--raw' because the result is
;; already the text these tasks want.  `nix-instantiate' is in a flake's world by
;; definition: this set cannot be built without it.

(define lock-query
  (text
   "let"
   (format #f "  lock = builtins.fromJSON (builtins.readFile ./~a);" lock-file)
   "  nodes = lock.nodes;"
   "  lockedOf = node: node.locked or { };"
   "  originalOf = node: node.original or { };"
   "  typeOf = node: (lockedOf node).type or (originalOf node).type or \"unknown\";"
   "  refOf = node: (lockedOf node).ref or (originalOf node).ref or \"\";"
   "  revOf = node: (lockedOf node).rev or \"\";"
   "  urlOf = node:"
   "    let l = lockedOf node; o = originalOf node; in"
   "    if typeOf node == \"github\""
   "    then \"https://github.com/${l.owner or o.owner}/${l.repo or o.repo}\""
   "    else l.url or o.url or \"\";"
   "  describe = name:"
   "    let node = nodes.${name}; in"
   "    \"${name}\\t${typeOf node}\\t${urlOf node}\\t${refOf node}\\t${revOf node}\";"
   "in"
   "builtins.concatStringsSep \"\\n\" (map describe (builtins.attrNames nodes))"))

(define (query command)
  "Run COMMAND and return what it printed, even when the run is a dry run.

`capture' answers nothing in a dry run, which is right for a command that exists
only to change something.  Reading what a pin says changes nothing, and a dry run
of `update' is only worth having when it can say what it would move, so the
reading half of these tasks goes through here."
  (let* ((process (open-input-pipe command))
         (output (get-string-all process)))
    (close-pipe process)
    output))

(define (locked-inputs)
  "Return what LOCK-FILE pins, as (NAME TYPE URL REF REV) lists, in name order."
  (unless (file-exists? lock-file)
    (task-error "no ~a in this directory" #:args (list lock-file)
                #:hint "Run this task from the root of the nix-jointhefreeworld checkout."))
  (map (lambda (line) (string-split line #\tab))
       (remove string-null?
               (string-lines
                (string-trim-right
                 (query (string-join (list "nix-instantiate" "--eval" "--strict" "--raw"
                                           "--expr" (shell-quote lock-query))
                                     " ")))))))

;; ====== Reading the projects ======

(define (ls-remote . arguments)
  "Run `git ls-remote' with ARGUMENTS, returning its lines, or #f when it fails.

A repository that is gone -- a project that moved and left no forwarding, a URL
with a typo in it -- answers nothing, and for these tasks that is a finding
rather than an error: it is reported against the pin that names it.  A lost
packet answers nothing too, so the call is made up to three times before the
silence becomes that finding: a check that cries wolf on one hiccup is a check
nobody trusts.

Git's own complaint is sent to /dev/null: the report already says which pin could
not be read, and three retries' worth of `fatal:' lines under it would bury the
run rather than explain it."
  (let loop ((attempts 3))
    (let ((output
           (string-trim
            (query (string-append
                    (string-join (map shell-quote (cons* "git" "ls-remote" arguments))
                                 " ")
                    " 2>/dev/null")))))
      (cond ((not (string-null? output)) (string-lines output))
            ((> attempts 1) (sleep 2) (loop (- attempts 1)))
            (else #f)))))

(define (ref-and-commit line)
  "Split one `git ls-remote' LINE into (REF . COMMIT)."
  (let ((fields (string-split line #\tab)))
    (cons (if (> (length fields) 1) (second fields) "")
          (first fields))))

(define (full-ref ref)
  "Return REF as a ref `git ls-remote' accepts, defaulting to the remote HEAD."
  (cond ((string-null? ref) "HEAD")
        ((string-prefix? "refs/" ref) ref)
        (else (string-append "refs/heads/" ref))))

(define (branch-of ref)
  "Return the branch name REF names, or HEAD when it names no branch."
  (cond ((string-prefix? "refs/heads/" ref)
         (string-drop ref (string-length "refs/heads/")))
        ((string-null? ref) "HEAD")
        ((string-prefix? "refs/" ref) ref)
        (else ref)))

(define (remote-commit url ref)
  "Return the commit REF names in URL, or #f when URL cannot be read."
  (let ((lines (ls-remote url (full-ref ref))))
    (and (pair? lines)
         (cdr (ref-and-commit (first lines))))))

(define (remote-tags url)
  "Return URL's tags as an alist of tag name to commit, or #f when URL is unreadable.

`git ls-remote --tags' prints an annotated tag twice: the tag object, then the
commit it points at, as `<tag>^{}'.  The second line comes last and wins here, so
the commit reported is the one the lock would record."
  (let ((lines (ls-remote "--tags" url)))
    (and lines
         (let ((tags (make-hash-table)))
           (for-each
            (lambda (line)
              (let* ((ref-and (ref-and-commit line))
                     (ref (car ref-and)))
                (when (string-prefix? "refs/tags/" ref)
                  (let ((name (string-drop ref (string-length "refs/tags/"))))
                    (hash-set! tags
                               (if (string-suffix? "^{}" name)
                                   (string-drop-right name 3)
                                   name)
                               (cdr ref-and))))))
            lines)
           (hash-map->list cons tags)))))

;; ====== Comparing release names ======
;;
;; A tag is a release name, and release names are ordered the way `sort -V'
;; orders them: v0.9.10 comes after v0.9.9, where a string comparison would put
;; it before.  Runs of digits are compared as numbers and everything else as
;; text, so v0.2.0 next to v1.24.0 sorts the way a reader expects.

(define (version-parts version)
  "Split VERSION into its runs of digits and its runs of everything else."
  (let loop ((chars (string->list version)) (run '()) (digits? #f) (parts '()))
    (define (flush)
      (if (null? run)
          parts
          (let ((text (list->string (reverse run))))
            (cons (if (and digits? (string->number text))
                      (string->number text)
                      text)
                  parts))))
    (cond ((null? chars) (reverse (flush)))
          ((eq? (char-numeric? (car chars)) digits?)
           (loop (cdr chars) (cons (car chars) run) digits? parts))
          (else
           (loop (cdr chars) (list (car chars)) (char-numeric? (car chars)) (flush))))))

(define (version<? a b)
  "Return #t when release name A is older than release name B."
  (let loop ((as (version-parts a)) (bs (version-parts b)))
    (cond ((null? as) (not (null? bs)))
          ((null? bs) #f)
          ((and (number? (car as)) (number? (car bs)))
           (cond ((< (car as) (car bs)) #t)
                 ((> (car as) (car bs)) #f)
                 (else (loop (cdr as) (cdr bs)))))
          ((and (string? (car as)) (string? (car bs)))
           (cond ((string<? (car as) (car bs)) #t)
                 ((string>? (car as) (car bs)) #f)
                 (else (loop (cdr as) (cdr bs)))))
          (else (loop (cdr as) (cdr bs))))))

(define (latest-tag tags)
  "Return the (TAG . COMMIT) pair in TAGS that names the newest release."
  (let loop ((rest (cdr tags)) (newest (first tags)))
    (if (null? rest)
        newest
        (let ((candidate (first rest)))
          (loop (cdr rest)
                (if (version<? (car newest) (car candidate)) candidate newest))))))

;; ====== What one pin says ======
;;
;; One alist per input, so that the report and the updater read the same fields
;; instead of deriving them twice:
;;
;;   name           the input, as the lock names it
;;   kind           tag or branch, which is how its pin is moved
;;   url            where the project lives
;;   ref, rev       what the lock pins
;;   file           the flake file that declares it, or #f if none does
;;   pinned         the tag, or the branch, as it is written there
;;   latest         the newest tag, or the branch (which does not move its name)
;;   latest-commit  the commit behind latest
;;   state          ok, behind, or held
;;   sentence       the line the report prints for it

(define (make-pin name kind url ref rev file pinned latest latest-commit state sentence)
  (list (cons 'name name) (cons 'kind kind) (cons 'url url) (cons 'ref ref)
        (cons 'rev rev) (cons 'file file) (cons 'pinned pinned)
        (cons 'latest latest) (cons 'latest-commit latest-commit)
        (cons 'state state) (cons 'sentence sentence)))

(define (pin-field pin key)
  "Return PIN's KEY."
  (cdr (assq key pin)))

(define (hold-reason name)
  "Return why the pin named NAME is held, or #f when it is not."
  (let ((entry (assoc name held-pins)))
    (and entry (cdr entry))))

(define (declares-line? name line)
  "Return #t when LINE declares the input NAME, as `name = { ... }' does."
  (let ((trimmed (string-trim line)))
    (and (string-prefix? name trimmed)
         (let ((rest (string-trim (string-drop trimmed (string-length name)))))
           (string-prefix? "=" rest)))))

(define (declaring-file name)
  "Return the flake file that declares the input NAME, or #f when none does.

An input is written once, as a line that starts with its name and an `=', in the
flake that declares it -- so the file is found by reading the three of them
rather than by carrying a table of which project belongs to which half."
  (find (lambda (file)
          (and (file-exists? file)
               (any (lambda (line) (declares-line? name line))
                    (string-lines (read-file file)))))
        flake-files))

(define (short-commit commit)
  "Return COMMIT abbreviated, the way git abbreviates one."
  (string-take commit (min 10 (string-length commit))))

(define (scan-input input)
  "Return what INPUT's pin says, as an alist of fields (see `make-pin').

A pin that is behind and named in `held-pins' is `held' rather than `behind': the
report still says so, and `maak update' leaves it where it is."
  (let* ((name (first input))
         (url (third input))
         (ref (fourth input))
         (rev (fifth input))
         (file (declaring-file name))
         (hold (hold-reason name))
         (tag? (string-prefix? "refs/tags/" ref))
         (pinned (if tag?
                     (string-drop ref (string-length "refs/tags/"))
                     (branch-of ref))))
    (if tag?
        (let ((tags (remote-tags url)))
          (cond
           ((not tags)
            (make-pin name 'tag url ref rev file pinned #f #f 'behind
                      (format #f "cannot read ~a" url)))
           ((null? tags)
            (make-pin name 'tag url ref rev file pinned #f #f 'behind
                      (format #f "~a publishes no tags" url)))
           (else
            (let ((latest (latest-tag tags)))
              (cond
               ((string=? pinned (car latest))
                (make-pin name 'tag url ref rev file pinned
                          (car latest) (cdr latest) 'ok
                          (format #f "~a, up to date" pinned)))
               ((version<? pinned (car latest))
                (make-pin name 'tag url ref rev file pinned
                          (car latest) (cdr latest)
                          (if hold 'held 'behind)
                          (if hold
                              (format #f "~a, held: ~a" pinned hold)
                              (format #f "~a -> ~a (~a)"
                                      pinned (car latest) (short-commit (cdr latest))))))
               (else
                (make-pin name 'tag url ref rev file pinned
                          (car latest) (cdr latest) 'behind
                          (format #f "~a is not a tag of ~a, which stops at ~a"
                                  pinned url (car latest)))))))))
        (let ((head (remote-commit url ref)))
          (cond
           ((not head)
            (make-pin name 'branch url ref rev file pinned #f #f 'behind
                      (format #f "cannot read ~a at ~a" pinned url)))
           ((string=? head rev)
            (make-pin name 'branch url ref rev file pinned rev head 'ok
                      (format #f "~a at ~a, up to date" pinned (short-commit rev))))
           (else
            (make-pin name 'branch url ref rev file pinned rev head
                      (if hold 'held 'behind)
                      (if hold
                          (format #f "~a at ~a, held: ~a"
                                  pinned (short-commit rev) hold)
                          (format #f "~a moved: ~a -> ~a"
                                  pinned (short-commit rev) (short-commit head))))))))))

(define (scan-all)
  "Return (PROJECT-PINS . NIXPKGS-PIN) for the whole lock.

The two halves of the set travel inside the lock as path inputs, so their own
inputs are in here too: one pass covers the tags, the branches of the projects,
and the branches of the nixpkgs fork the Guile dependencies come from."
  (let* ((inputs (locked-inputs))
         (nixpkgs (find (lambda (input) (string=? (first input) nixpkgs-input)) inputs))
         (projects (remove (lambda (input)
                             (let ((name (first input))
                                   (type (second input)))
                               (or (string=? type "path")
                                   (string=? name "root")
                                   (string=? name nixpkgs-input))))
                           inputs)))
    (cons (map scan-input projects)
          (and nixpkgs (scan-input nixpkgs)))))

;; ====== Reporting ======

(define (pad-right str width)
  "Return STR padded with spaces to WIDTH, so a column of them lines up."
  (string-append str (make-string (max 0 (- width (string-length str))) #\space)))

(define (say fmt . args)
  "Print one formatted line, unless the run is quiet."
  (unless (quiet?)
    (apply format #t fmt args)))

(define (print-pins pins)
  "Print PINS, one line each, with their names in one column."
  (let ((width (apply max 0 (map (lambda (pin) (string-length (pin-field pin 'name)))
                                 pins))))
    (for-each
     (lambda (pin)
       (say "  ~a  ~a\n" (pad-right (pin-field pin 'name) width)
            (pin-field pin 'sentence)))
     pins)))

(define (state-is? state)
  "Return a predicate that holds for the pins in STATE."
  (lambda (pin) (eq? (pin-field pin 'state) state)))

(define (stale-holds pins)
  "Return the names `held-pins' holds that PINS no longer report as held."
  (remove (lambda (entry)
            (find (lambda (pin)
                    (and (string=? (pin-field pin 'name) (car entry))
                         (eq? (pin-field pin 'state) 'held)))
                  pins))
          held-pins))

(define (print-held pins)
  "Print the pins that are held, with the reason each one stays where it is."
  (unless (null? pins)
    (say "\n  held, and not part of a release:\n")
    (print-pins pins)))

(define (print-stale-holds pins)
  "Note the entries of `held-pins' that PINS no longer report as held.

A hold is a note to the next release, not a permanent exemption: when the release
moves, the entry is dead weight and its line says so instead of hiding."
  (for-each (lambda (entry)
              (say "\n  note: ~a is not held any more; drop it from held-pins.\n"
                   (car entry)))
            (stale-holds pins)))

(define (print-nixpkgs pin)
  "Print the nixpkgs line, out of the count."
  (when pin
    (say "\n  ~a (not counted)  ~a\n" nixpkgs-input (pin-field pin 'sentence))))

;; ====== Maak tasks ======

(define (default)
  "List the tasks this Maak file offers."
  (list-tasks))

;; `check-updates' -- what this set ships, against what the projects publish.
;;
;; The set is a flake of other flakes: each project is pinned to a tag or to a
;; branch, and the pin is what the channel builds until somebody moves it.  The
;; task scans the lock -- the tagged projects, the branch followers, and the
;; branches of the nixpkgs fork the Guile dependencies come from -- and asks each
;; repository what it has now: the newest tag for a project pinned to a tag, the
;; commit a branch points at for one pinned to a branch.  A project that cut a
;; release after this set pinned it, a branch that moved, or a repository that
;; stopped answering is a line that does not say `up to date'.  The task then
;; fails naming the pins that are behind, so a release can open with it.
;;
;; flake.lock rather than flake.nix, because a branch's revision is only written
;; there: what a tag says a project released and what this channel builds are two
;; different statements, and the second one is the one worth checking.
;;
;; Read-only, network-bound (one `git ls-remote' per input), and honest in a dry
;; run: `maak -n check-updates' prints the same report, since reading a remote
;; changes nothing.
;;
;; The docstring stays short because maak prints it before every run, and
;; `maak --list' is where the rest of the set's documentation lives.

(define (check-updates)
  "Report each pin in flake.lock against the release its project publishes now.

The run fails, naming the pins that are behind, so it can open a release."
  (let* ((scanned (scan-all))
         (pins (car scanned))
         (nixpkgs (cdr scanned))
         (behind (filter (state-is? 'behind) pins))
         (held (filter (state-is? 'held) pins)))
    (say "\n~a pins in ~a:\n\n" (length pins) lock-file)
    (print-pins pins)
    (print-nixpkgs nixpkgs)
    (say "\n~a of ~a up to date~a~a.\n"
         (- (length pins) (length behind) (length held))
         (length pins)
         (if (null? behind) "" (format #f ", ~a behind" (length behind)))
         (if (null? held) "" (format #f ", ~a held" (length held))))
    (print-stale-holds pins)
    (unless (null? behind)
      (let ((count (length behind)))
        (task-error "~a pin~a behind: ~a"
                    #:args (list count
                                 (if (= count 1) " is" "s are")
                                 (string-join (map (lambda (pin)
                                                     (pin-field pin 'name))
                                                   behind)
                                              ", "))
                    #:hint
                    (string-append "`maak update' moves every pin that is behind, "
                                   "and `nix flake check' then builds the set."))))))

;; `update' -- the same scan, acted on.
;;
;; A tag pin is a string in the flake that declares it, so the task rewrites that
;; string -- the URL and the ref together, which is unique in the file -- rather
;; than restating how a pin is spelled.  A branch pin is moved by nix itself,
;; with `nix flake update <input>', in the flake that declares it.
;;
;; Then the locks, from the inside out: a half whose flake.nix changed is
;; relocked first, and the set is told about it with `nix flake update <half>',
;; because `nix flake lock' at the root does not re-read the halves' locks.  The
;; set's own lock comes last.
;;
;; Only pins that are behind move.  A held pin is skipped with its reason in the
;; report, and nixpkgs is left to `nix flake update nixpkgs', which is a decision
;; about every package's dependencies rather than about one release.
;;
;; `maak -n update' says what it would move and changes nothing: the scan is a
;; read, and the writes and the nix calls are the parts maak's dry run covers.

(define (update)
  "Move every pin that is behind to the release its project publishes now.

Tags are rewritten in the flake that declares them, branches are moved with
`nix flake update', and the locks are relocked inside out.  Held pins and
nixpkgs stay where they are; `nix flake check' is what builds the result."
  (let* ((scanned (scan-all))
         (pins (car scanned))
         (nixpkgs (cdr scanned))
         (behind (filter (state-is? 'behind) pins))
         (held (filter (state-is? 'held) pins)))
    (if (null? behind)
        (say "\nEvery pin in ~a is current.\n" lock-file)
        (begin
          (say "\n~a pin~a to move:\n\n" (length behind)
               (if (= 1 (length behind)) "" "s"))
          (print-pins behind)
          (say "\n")
          (for-each move-pin behind)
          (relock behind)
          (unless (dry-run?)
            (say "\n~a now pins:\n\n" lock-file)
            (print-moved behind))))
    (print-held held)
    (print-stale-holds pins)
    (print-nixpkgs nixpkgs)
    (unless (or (null? behind) (dry-run?))
      (say "\nRun `nix flake check' to build the set.\n"))))

(define (move-pin pin)
  "Move PIN to the release its project publishes now."
  (unless (pin-field pin 'file)
    (task-error "cannot find where ~a is declared" #:args (list (pin-field pin 'name))
                #:hint (format #f "Looked for a line naming it in ~a."
                               (string-join flake-files ", "))))
  (if (eq? (pin-field pin 'kind) 'tag)
      (rewrite-tag pin)
      (move-branch pin)))

(define (rewrite-tag pin)
  "Rewrite PIN's tag in the flake file that declares it."
  (let* ((name (pin-field pin 'name))
         (file (pin-field pin 'file))
         (url (pin-field pin 'url))
         (old (format #f "~a?ref=refs/tags/~a" url (pin-field pin 'pinned)))
         (new (format #f "~a?ref=refs/tags/~a" url (pin-field pin 'latest)))
         (text (read-file file)))
    (unless (string-contains text old)
      (task-error "~a is not in ~a" #:args (list old file)
                  #:hint "The pin is written differently now; move it by hand."))
    (if (dry-run?)
        (say "[DRY-RUN]: would rewrite ~a in ~a\n" new file)
        (begin
          (write-file file (string-replace-substring text old new))
          (say "  ~a  ~a -> ~a in ~a\n" (pad-right name 24)
               (pin-field pin 'pinned) (pin-field pin 'latest) file)))))

(define (move-branch pin)
  "Move PIN's branch with `nix flake update', in the flake that declares it."
  (let* ((file (pin-field pin 'file))
         (directory (dirname file)))
    (say "  ~a  ~a in ~a\n" (pad-right (pin-field pin 'name) 24)
         (pin-field pin 'pinned) file)
    (with-directory directory
      (lambda ()
        (run (append nix-argv (list "flake" "update" (pin-field pin 'name))))))))

(define (relock pins)
  "Relock the flakes PINS touched, from the halves up to the set."
  (let* ((files (delete-duplicates
                 (filter (lambda (file) file)
                         (map (lambda (pin) (pin-field pin 'file)) pins))))
         (halves (remove (lambda (file) (string=? file "flake.nix")) files)))
    (for-each
     (lambda (file)
       (say "\n  relocking ~a\n" file)
       (with-directory (dirname file)
         (lambda () (run (append nix-argv (list "flake" "lock"))))))
     halves)
    (when (or (member "flake.nix" files) (pair? halves))
      (say "\n  relocking ~a\n" "flake.nix")
      (run (append nix-argv (list "flake" "lock"))))
    ;; `nix flake lock' at the root leaves the halves as they were, so each half
    ;; that moved is read back in as its own input.
    (for-each
     (lambda (file)
       (say "\n  reading ~a back in\n" file)
       (run (append nix-argv
                    (list "flake" "update" (basename (dirname file))))))
     halves)))

(define (print-moved pins)
  "Print the revisions PINS carry now, read from the lock that was just written."
  (let* ((inputs (locked-inputs))
         (width (apply max 0 (map (lambda (pin)
                                    (string-length (pin-field pin 'name)))
                                  pins))))
    (for-each
     (lambda (pin)
       (let* ((name (pin-field pin 'name))
              (row (find (lambda (input) (string=? (first input) name)) inputs))
              (ref (fourth row))
              (label (if (string-prefix? "refs/tags/" ref)
                         (string-drop ref (string-length "refs/tags/"))
                         (branch-of ref))))
         (say "  ~a  ~a at ~a\n" (pad-right name width) label (short-commit (fifth row)))))
     pins)))

;; ====== Releases ======
;;
;; One ritual, the same in every repository that keeps this block:
;;
;;   maak version        the version this checkout would be released as
;;   maak version-check  do the files that name the version name the same one?
;;   maak sync-version   write the version source's version into its copies
;;   maak release [X.Y.Z] [NOTES]
;;                       the whole ritual: the copies, the notes, the gate, the
;;                       commit, the tag, the push, and the release on the forge
;;
;; The version is written by hand once, in the version source.  Every other
;; place that cannot read it carries a copy, found by a regular expression
;; rather than by a line number, and only the captured span is ever rewritten,
;; so each file keeps its own wording, quoting and alignment.  A pattern that
;; stops matching is reported instead of silently checking nothing.
;;
;; The tasks are `version', `version-check', `sync-version' and `release'; the
;; procedures they are made of are hidden from the listings.

;; ---- What this repository calls things ------------------------------------

(define package-name "nix-jointhefreeworld")

;; The file the version is written by hand in, and the pattern that finds it
;; there -- the first group is the version.  #f when the repository keeps no
;; version of its own; then the newest tag is the version and `maak release
;; X.Y.Z' is how it moves.
(define version-source #f)
(define version-source-pattern
  "")

;; Every other file that carries the version, and the pattern that finds it
;; there.  The first group of each pattern is the version.
(define version-copies
  '())

;; The file the release notes are kept in, the level its release headings are
;; written at, and the heading its notes sit under.  #f when the repository
;; keeps no notes of its own.
(define changelog-file #f)
(define changelog-level "*")

;; The Debian changelog and the distribution recipe whose %changelog is a list
;; of releases.  #f where the repository has neither.
(define debian-changelog-file #f)
(define spec-file #f)

;; What has to pass before the release commit is made, as tasks of this file.
(define release-gate '())

;; #t when the tag workflow publishes the release itself, with the artefacts
;; that repository ships; #f when `maak release' opens it on the forge.
(define release-by-workflow? #f)

;; Files whose *name* carries the version -- a badge that shows it, a formula
;; that is matched by it -- are listed here as the directory they live in and
;; the prefix their name carries, and `sync-version' renames them: rewriting the
;; references without renaming the file would leave a link to nothing.
(define version-paths '())

;; A file that records the version and has to be regenerated rather than
;; written -- a lock file naming the package's own version -- is refreshed by
;; this command once the copies are written.  `()' where there is none.
(define version-refresh '())

;; The library's own helpers, bound under names of this block's making: a
;; repository is free to name a task `run' or `git', and such a task would
;; otherwise be what this ritual called.
(define release-run (@ (maak maak) run))
(define release-capture (@ (maak maak) capture))
(define release-read (@ (maak maak) read-file))
(define release-write (@ (maak maak) write-file))
(define release-move (@ (maak maak) mv))
(define release-git (@ (maak maak) git))
(define release-git-output (@ (maak maak) git-output))
(define release-git-tags (@ (maak maak) git-tags))
(define release-git-tag (@ (maak maak) git-tag))
(define release-git-describe-tag (@ (maak maak) git-describe-tag))
(define release-git-dirty? (@ (maak maak) git-dirty?))

;; ---- Reading and writing the version --------------------------------------

(define (release-text file)
  "Return the whole of FILE, or #f when the checkout does not keep it."
  (and file (file-exists? file) (release-read file)))

(define (release-match pattern text)
  "Return the version PATTERN finds in TEXT, or #f."
  (let ((found (and text (string-match pattern text))))
    (and found (match:substring found 1))))

(define (release-rewrite pattern text version)
  "Return TEXT with the span PATTERN captures replaced by VERSION."
  (regexp-substitute/global
   #f pattern text 'pre
   (lambda (match)
     (regexp-substitute/global #f "[0-9]+\\.[0-9]+\\.[0-9]+"
                               (match:substring match 0)
                               'pre version 'post))
   'post))

(define (release-version)
  "Return the version this checkout would be released as.

The version source answers, and a repository that keeps none is released as
the newest tag says."
  (or (release-match version-source-pattern (release-text version-source))
      (let ((tag (release-git-describe-tag)))
        (if (and tag (not (string=? tag "")))
            (let ((bare (if (string-prefix? "v" tag)
                            (substring tag 1)
                            tag)))
              (if (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (release-match "([0-9]+\\.[0-9]+\\.[0-9]+)" bare)
                  (task-error "release: the newest tag (~a) names no version"
                              #:args (list tag)
                              #:hint "Name the version source, or tag a version.")))
            (task-error "release: this checkout names no version"
                        #:hint "Write one in the version source, or tag one.")))))

(define (release-disagreements version)
  "Return the copies that do not say VERSION, as (FILE . WHAT IT SAYS)."
  (let loop ((sites version-copies) (found '()))
    (if (null? sites)
        (reverse found)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file))
               (said (release-match (cdr site) text)))
          (cond ((not text)
                 (loop (cdr sites)
                       (cons (cons file "is not in the working tree") found)))
                ((not said)
                 (loop (cdr sites)
                       (cons (cons file "has no version this task can find")
                             found)))
                ((string=? said version) (loop (cdr sites) found))
                (else (loop (cdr sites) (cons (cons file said) found))))))))

(define (release-rename-in dir prefix names version)
  "Rename the NAMES under DIR that carry PREFIX and another version."
  (let loop ((names names) (renamed '()))
    (if (null? names)
        renamed
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found (not (string=? (match:substring found 1) version)))
              (let* ((start (match:start found 1))
                     (end (match:end found 1))
                     (target (~ "~a~a~a"
                                (substring name 0 start)
                                version
                                (substring name end))))
                (release-move (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                (loop (cdr names)
                      (cons (cons (~ "~a/~a" dir name) (~ "~a/~a" dir target))
                            renamed)))
              (loop (cdr names) renamed))))))

(define (release-rename! version)
  "Rename every file whose name carries another version, and return the pairs.

A missing directory is not an error: a project that keeps no badge keeps no
directory either, and a checkout is allowed to be a source tarball."
  (let loop ((places version-paths) (renamed '()))
    (if (null? places)
        (reverse renamed)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse (release-rename-in dir prefix names version))
                        renamed))))))

(define (release-stale-names version)
  "Return the files whose name carries a version other than VERSION."
  (let loop ((places version-paths) (stale '()))
    (if (null? places)
        (reverse stale)
        (let* ((place (car places))
               (dir (car place))
               (prefix (cdr place))
               (names (if (file-exists? dir)
                          (string-split
                           (string-trim-both (release-capture (~ "ls -1 ~a" dir)))
                           #\newline)
                          '())))
          (loop (cdr places)
                (append (reverse
                         (release-stale-in dir prefix names version))
                        stale))))))

(define (release-stale-in dir prefix names version)
  "Return the NAMES under DIR whose PREFIX is followed by another version."
  (let loop ((names names) (stale '()))
    (if (null? names)
        stale
        (let* ((name (car names))
               (wanted (~ "^~a([0-9]+\\.[0-9]+\\.[0-9]+)" (regexp-quote prefix)))
               (found (string-match wanted name)))
          (if (and found
                   (not (string=? (match:substring found 1) version)))
              (loop (cdr names) (cons (~ "~a/~a" dir name) stale))
              (loop (cdr names) stale))))))

(define (release-sync! version)
  "Write VERSION into every copy, and return the files that changed."
  (let loop ((sites version-copies) (changed '()))
    (if (null? sites)
        (reverse changed)
        (let* ((site (car sites))
               (file (car site))
               (text (release-text file)))
          (if (not text)
              (loop (cdr sites) changed)
              (let ((rewritten (release-rewrite (cdr site) text version)))
                (if (string=? text rewritten)
                    (loop (cdr sites) changed)
                    (begin
                      (release-write file rewritten)
                      (loop (cdr sites) (cons file changed))))))))))

;; ---- The words a release carries ------------------------------------------

(define (release-refresh!)
  "Regenerate the files that record the version rather than carry a copy."
  (unless (null? version-refresh)
    (release-run version-refresh #:verbose? #t)))

(define (release-indent text)
  "Return TEXT as the body of an Org bullet, its later lines indented."
  (let ((lines (string-split (string-trim-both text) #\newline)))
    (string-join
     (cons (car lines) (map (lambda (line) (~ "  ~a" line)) (cdr lines)))
     "\n")))

(define (release-day) (string-trim-both (release-capture "date +%Y-%m-%d")))

(define (release-stamp) (string-trim-both (release-capture "date -R")))

(define (release-maintainer)
  "Return the name and address a changelog entry is signed with."
  (~ "~a <~a>"
     (string-trim-both (release-git-output (list "config" "user.name")))
     (string-trim-both (release-git-output (list "config" "user.email")))))

(define (release-changelog-heading text)
  "Return the match of the first release heading in TEXT, or #f.

A release heading is `** v1.2.3' -- the level this file says its releases are
written at, and a version that may carry the `v' the file gives it.  It is
found by walking the matches rather than by anchoring with `^', which this
regexp engine reads as the start of the whole string rather than of a line."
  (let ((pattern (~ "~a(v?)([0-9]+\\.[0-9]+\\.[0-9]+)"
                    (regexp-quote (string-append changelog-level " ")))))
    (let loop ((offset 0))
      (let ((found (string-match pattern text offset)))
        (cond ((not found) #f)
              ((or (= (match:start found) 0)
                   (char=? (string-ref text (1- (match:start found))) #\newline))
               found)
              (else (loop (+ 1 (match:start found)))))))))

(define (release-changelog! version notes)
  "Write the entry for VERSION into the changelog, where the releases begin.

Returns the file when it changed, and #f when the repository keeps no notes or
the entry was already there."
  (let ((text (release-text changelog-file)))
    (if (not text)
        #f
        (let* ((heading (release-changelog-heading text))
               (prefix (if heading (match:substring heading 1) ""))
               (wanted (~ "~a ~a~a" changelog-level prefix version))
               (entry (~ "~a ~a~a (~a)\n\n~a* Changed\n\n- ~a\n\n"
                         changelog-level prefix version (release-day)
                         changelog-level (release-indent notes))))
          (if (string-contains text wanted)
              #f
              (if heading
                  (begin
                    (release-write changelog-file
                                   (~ "~a~a~a"
                                      (substring text 0 (match:start heading))
                                      entry
                                      (substring text (match:start heading))))
                    changelog-file)
                  (task-error "release: ~a has no release heading this task can find"
                              #:args (list changelog-file)
                              #:hint "Write one as (** v0.0.1 (2026-01-01)).")))))))

(define (release-debian! version notes)
  "Write the Debian changelog entry for VERSION, signed and dated today."
  (let ((text (release-text debian-changelog-file)))
    (and text
         (let* ((package (or (release-match "^(\\S+) \\(" text) package-name))
                (entry (~ "~a (~a-1) unstable; urgency=medium\n\n  * ~a\n\n -- ~a  ~a\n\n"
                          package version (release-indent notes)
                          (release-maintainer) (release-stamp))))
           (release-write debian-changelog-file (~ "~a~a" entry text))
           debian-changelog-file))))

(define (release-spec! version notes)
  "Write the %changelog entry for VERSION into the distribution recipe."
  (let ((text (release-text spec-file))
        ;; The recipe's dates are read in the C locale whatever the machine
        ;; says, so `rpm -q --changelog' reads the same everywhere.
        (stamp (string-trim-both (release-capture "LC_ALL=C date +'%a %b %d %Y'"))))
    (and text (string-contains text "%changelog")
         (let* ((at (+ (string-contains text "%changelog")
                       (string-length "%changelog")))
                (entry (~ "\n* ~a ~a - ~a\n- ~a"
                          stamp (release-maintainer) version
                          (release-indent notes))))
           (release-write spec-file (~ "~a~a~a"
                                    (substring text 0 at)
                                    entry
                                    (substring text at)))
           spec-file))))

(define (release-notes-text version notes)
  "Return the release notes for VERSION, read from a file when NOTES names one."
  (let ((notes (and notes (string-trim-both notes))))
    (cond ((not notes) "A version bump; nothing else changed.")
          ((file-exists? notes) (string-trim-both (read-file notes)))
          (else notes))))

(define (release-body version notes)
  "Return the body the release is published with.

A repository that keeps no notes file has none to point at, so the sentence
says what that checkout does instead of describing one it does not have."
  (~ "## Changed\n\n- ~a\n\n## Notes\n\n~a ~a: ~a\n"
     (release-indent notes) package-name version
     (if changelog-file
         "the notes are the changelog's, and the tag is on the commit that wrote them."
         "no tracked file carries the version, so the tag is the version and this release is its record.")))

;; ---- The gate, the commit, the tag, the push, the release -----------------

(define (release-gate!)
  "Run every task the release has to pass, in the order they are named."
  (for-each (lambda (task) (release-run (list "maak" task) #:verbose? #t))
            release-gate))

(define (release-commit! version notes)
  "Commit the release VERSION, and return what was committed.

A repository whose version lives in the tag has nothing to write into the tree,
and the release commit is still the record the tag points at, so it is allowed
to be empty."
  (let ((message (~ "chore: Release v~a\n\nWrite ~a into the files that carry the version, and the notes\nthat say what the release is.\n\n~a"
                    version version notes)))
    (release-git (list "commit" "--allow-empty" "--all" "-m" message) #:verbose? #t)
    message))

(define (release-tag! version)
  "Tag the release commit, and return the tag."
  (let ((tag (~ "v~a" version)))
    (if (member tag (release-git-tags))
        (task-error "release: ~a is already a tag; bump the version first"
                    #:args (list tag)
                    #:hint "Write the next version into the version source.")
        (begin
          (release-git-tag tag #:message (~ "~a ~a" package-name version))
          tag))))

(define (release-publish! version notes)
  "Push the release, and open it on the forge unless the tag workflow does."
  (let* ((tag (~ "v~a" version))
         (branch (string-trim-both
                  (release-git-output (list "rev-parse" "--abbrev-ref" "HEAD")))))
    (release-git (list "push" "origin" branch) #:verbose? #t)
    (release-git (list "push" "origin" tag) #:verbose? #t)
    (if release-by-workflow?
        (log-info "Tagged ~a; the tag workflow publishes the release." tag)
        (begin
          (release-run (list "gh" "release" "create" tag
                     "--title" (~ "~a ~a" package-name version)
                     "--notes" (release-body version notes))
               #:verbose? #t)
          (log-info "Released ~a ~a." package-name version)))))

;; ---- The tasks ------------------------------------------------------------

(define (version)
  "Print the version this checkout would be released as."
  (log-info "~a ~a" package-name (release-version)))

(define (version-check)
  "Check that every file that names the version names the same one.

This is the reading half of `sync-version', and what a pipeline runs: a copy
that drifted is a release that would ship two answers to what it is."
  (let* ((version (release-version))
         (wrong (append (release-disagreements version)
                        (map (lambda (file)
                               (cons file "is named for another version"))
                             (release-stale-names version)))))
    (if (null? wrong)
        (log-info "Every file that names the version says ~a~a."
                  version
                  (if (null? version-copies)
                      ""
                      (~ " (~a file~a)"
                         (length version-copies)
                         (if (= 1 (length version-copies)) "" "s"))))
        (begin
          (for-each (lambda (each)
                      (log-error "~a says ~a" (car each) (cdr each)))
                    wrong)
          (task-error "version-check: ~a file(s) disagree with ~a"
                      #:args (list (length wrong) version)
                      #:hint "Run `maak sync-version' to write the copies.")))))

(define (sync-version)
  "Write the version source's version into every file that carries a copy."
  (let* ((version (release-version))
         (changed (release-sync! version))
         (renamed (begin (release-refresh!) (release-rename! version))))
    (when (null? changed)
      (log-info "Every copy already says ~a." version))
    (for-each (lambda (file) (log-info "Wrote ~a into ~a." version file))
              changed)
    (for-each (lambda (pair)
                (log-info "Renamed ~a to ~a." (car pair) (cdr pair)))
              renamed)))

(define* (release #:optional version notes)
  "Cut a release: the copies, the notes, the gate, the commit, the tag, the push.

With VERSION, the version moves to it first -- written into the version source
-- and without one the version already written is released.  NOTES is what the
release says about itself: a sentence, or the name of a file that holds it.
They go into the changelog, the Debian changelog, the distribution recipe, and
the release on the forge.

The worktree has to be clean before this runs, so that the release commit is
the release and not everything a reader had in progress.  A version whose tag
already exists is refused rather than retagged, and a release whose gate fails
is not committed at all."
  (when (release-git-dirty?)
    (task-error "release: the worktree is not clean"
                #:hint "Commit or stash what is in progress, then run it again."))
  (let* ((version (if version
                      (begin
                        (unless (release-match "^([0-9]+\\.[0-9]+\\.[0-9]+)$" version)
                          (task-error "release: ~a does not look like a version"
                                      #:args (list version)
                                      #:hint "Name one as X.Y.Z."))
                        (when version-source
                          (let ((text (release-text version-source)))
                            (unless text
                              (task-error "release: no ~a in the working tree"
                                          #:args (list version-source)))
                            (release-write version-source
                                        (release-rewrite version-source-pattern
                                                         text version))))
                        version)
                      (release-version)))
         (tag (~ "v~a" version))
         (notes (release-notes-text version notes)))
    (when (member tag (release-git-tags))
      (task-error "release: ~a is already a tag; bump the version first"
                  #:args (list tag)
                  #:hint "Run `maak release X.Y.Z' with the next version."))
    (log-info "Releasing ~a ~a." package-name version)
    (release-sync! version)
    (release-refresh!)
    (release-rename! version)
    (release-changelog! version notes)
    (release-debian! version notes)
    (release-spec! version notes)
    (let ((wrong (release-disagreements version)))
      (unless (null? wrong)
        (for-each (lambda (each) (log-error "~a says ~a" (car each) (cdr each)))
                  wrong)
        (task-error "release: the copies do not agree on ~a" #:args (list version))))
    (release-gate!)
    (release-commit! version notes)
    (release-tag! version)
    (release-publish! version notes)))

;; The procedures above are what the tasks are made of, not tasks of their own:
;; the module's export list names the four tasks a project runs, and maak reads
;; the task list from it.
