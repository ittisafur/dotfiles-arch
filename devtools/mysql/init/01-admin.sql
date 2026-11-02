-- Runs only on first volume init (docker-entrypoint-initdb.d).
-- MYSQL_USER already exists from image env; elevate to full admin.
GRANT ALL PRIVILEGES ON *.* TO 'undefined'@'%' WITH GRANT OPTION;
FLUSH PRIVILEGES;
