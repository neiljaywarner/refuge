-- Run once on the existing Postgres 16 container, as the superuser.
-- The first-boot init script does not re-run, so this is a manual step.
--
--   docker exec -i refuge-demo-postgres \
--     psql -v ON_ERROR_STOP=1 -U postgres -v belong_pw="$BELONG_PREPROD_DB_PASSWORD" \
--     -f - < server/belong_preprod/ops/create_role.sql
--
-- Do not commit the password. Pass it with psql -v.

CREATE ROLE belong_preprod_user LOGIN PASSWORD :'belong_pw'
  NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

CREATE DATABASE belong_preprod OWNER belong_preprod_user;

REVOKE ALL ON DATABASE belong_preprod FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE belong_preprod TO belong_preprod_user;

\connect belong_preprod

REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE, CREATE ON SCHEMA public TO belong_preprod_user;
