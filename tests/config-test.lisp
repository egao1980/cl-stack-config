(in-package #:cl-stack-config/tests)

(defun %write-tmp-toml (text)
  (uiop:with-temporary-file (:pathname path :prefix "cl-stack-config-" :type "toml"
                             :keep t)
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string text out))
    path))

(deftest load-and-get
  (let* ((path (%write-tmp-toml "
features = [\"auth\", \"cache\"]

[database]
host = \"localhost\"
port = 5432
enabled = true
"))
         (c (cfg:load-config path :env nil)))
    (ok (string= "localhost" (cfg:get c "database.host")))
    (ok (= 5432 (cfg:get-integer c "database.port")))
    (ok (eq t (cfg:get-boolean c "database.enabled")))
    (ok (equal '("auth" "cache") (cfg:get-list c "features")))
    (ok (string= "localhost" (cfg:get (cfg:section c "database") "host")))
    (ok (signals (cfg:get c "missing") 'cfg:config-missing-error))
    (ok (string= "x" (cfg:get c "missing" :default "x")))))

(deftest env-overlay-wins-over-file
  (let* ((path (%write-tmp-toml "
[database]
host = \"file-host\"
port = 1
"))
         (c (cfg:load-config path :prefix "APP" :env t
                             :environ '(("APP_DATABASE__HOST" . "env-host")
                                        ("APP_DATABASE__PORT" . "99")))))
    (ok (string= "env-host" (cfg:get c "database.host")))
    (ok (= 99 (cfg:get-integer c "database.port")))))

(deftest overrides-win-over-env
  (let* ((path (%write-tmp-toml "debug = false
"))
         (c (cfg:load-config path :prefix "APP" :env t
                             :environ '(("APP_DEBUG" . "true"))
                             :overrides '(("debug" . nil)))))
    (ok (null (cfg:get-boolean c "debug")))))

(deftest typed-getters-on-strings
  "#12: env, .env and INI values are strings."
  (let* ((path (%write-tmp-toml "[server]
name = \"a\"
"))
         (c (cfg:load-config path :prefix "RVW" :env t
                                  :environ '(("RVW_SERVER__HOSTS" . "x, y,z")
                                             ("RVW_SERVER__EMPTY" . "")
                                             ("RVW_SERVER__PORT" . "80x-s3cret")))))
    (testing "get-list splits a string on commas"
      (ok (equal '("x" "y" "z") (cfg:get-list c "server.hosts")))
      (ok (null (cfg:get-list c "server.empty"))))
    (testing "get-integer on junk is a config-type-error with the path, no value"
      (let ((e (handler-case (cfg:get-integer c "server.port")
                 (error (e) e))))
        (ok (typep e 'cfg:config-type-error))
        (ok (equal "server.port" (cfg:config-error-path e)))
        (ok (not (search "s3cret" (princ-to-string e))))))
    (testing "get-boolean on junk does not print the value"
      (let ((e (handler-case (cfg:get-boolean c "server.port")
                 (error (e) e))))
        (ok (typep e 'cfg:config-type-error))
        (ok (not (search "s3cret" (princ-to-string e))))))))

(deftest config-error-without-message-prints
  "#12: no :message must not recurse into the report."
  (dolist (type '(cfg:config-error cfg:config-missing-error cfg:config-type-error
                  cfg:config-parse-error cfg:config-file-error))
    (let ((text (princ-to-string (make-condition type :path "a.b"))))
      (ok (search "a.b" text) text))))

(deftest with-config-dynamic
  (let* ((path (%write-tmp-toml "x = 1
"))
         (c (cfg:load-config path :env nil)))
    (cfg:with-config (c)
      (ok (= 1 (cfg:get nil "x"))))))

(defun %write-tmp-ini (text)
  (uiop:with-temporary-file (:pathname path :prefix "cl-stack-config-" :type "ini"
                             :keep t)
    (with-open-file (out path :direction :output :if-exists :supersede)
      (write-string text out))
    path))

(deftest load-ini-and-get
  "An .ini file is read as configparser reads it (cl-stack-config#10):
   whole-line comments only, lowercased option names, quotes kept."
  (let* ((path (%write-tmp-ini "
# comment
debug = true

[database]
host = localhost
Port = 5432
name = app db
password = s3#cr;t
quoted = \"app db\"
"))
         (c (cfg:load-config path :env nil)))
    (ok (eq :ini (cfg:config-format c)))
    (ok (eq t (cfg:get-boolean c "debug")))
    (ok (string= "localhost" (cfg:get c "database.host")))
    (ok (= 5432 (cfg:get-integer c "database.port")))
    (ok (string= "app db" (cfg:get-string c "database.name")))
    (ok (string= "s3#cr;t" (cfg:get-string c "database.password")))
    (ok (string= "\"app db\"" (cfg:get-string c "database.quoted")))))

(deftest load-ini-explicit-format
  (let* ((path (%write-tmp-toml "
[server]
port = 9
"))
         (c (cfg:load-config path :env nil :format :ini)))
    (ok (= 9 (cfg:get-integer c "server.port")))))

(deftest ini-env-overlay
  (let* ((path (%write-tmp-ini "
[database]
host = file-host
"))
         (c (cfg:load-config path :prefix "APP" :env t
                             :environ '(("APP_DATABASE__HOST" . "env-host")))))
    (ok (string= "env-host" (cfg:get c "database.host")))))
