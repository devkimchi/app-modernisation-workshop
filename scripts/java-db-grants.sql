\echo 'Granting the workshop application table permissions'
GRANT USAGE ON SCHEMA public TO :"web_identity_name", :"worker_identity_name";
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO :"web_identity_name";
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO :"web_identity_name";
GRANT SELECT, UPDATE ON ALL TABLES IN SCHEMA public TO :"worker_identity_name";
