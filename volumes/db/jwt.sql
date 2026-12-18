\set jwt_secret `echo "$JWT_SECRET"`
\set jwt_exp `echo "$JWT_EXP"`
\set pgdb `echo "${POSTGRES_DB:-postgres}"`

ALTER DATABASE postgres SET "app.settings.jwt_secret" TO :'jwt_secret';
ALTER DATABASE postgres SET "app.settings.jwt_exp" TO :'jwt_exp';

-- The app database is configurable (POSTGRES_DB=gigasecure_erp), so apply the
-- same settings there instead of assuming the default "postgres" database.
ALTER DATABASE :"pgdb" SET "app.settings.jwt_secret" TO :'jwt_secret';
ALTER DATABASE :"pgdb" SET "app.settings.jwt_exp" TO :'jwt_exp';
