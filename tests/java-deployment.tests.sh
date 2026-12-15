#!/usr/bin/env bash
set -e
unset CI
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
source "$ROOT/scripts/terminal-output.sh"
source "$ROOT/scripts/java-deployment.sh"
TEMPORARY="$ROOT/.test-output/deployment-bash.$$.$RANDOM"
mkdir -p "$TEMPORARY"
trap 'rm -rf -- "$TEMPORARY"' EXIT
APP="$TEMPORARY/app"
mkdir -p "$APP/infra/database" "$APP/web/src/main/resources" "$APP/web/src/test/resources" "$TEMPORARY/tmp"
export TMPDIR="$TEMPORARY/tmp"
printf 'name: fixture\n' > "$APP/azure.yaml"
printf '%s\n' '\set ON_ERROR_STOP on' '-- Grants are applied by the workshop scripts.' \
    'CREATE TABLE IF NOT EXISTS image_metadata (id varchar(255) PRIMARY KEY, uploaded_at timestamp DEFAULT now()::timestamp);' \
    "INSERT INTO image_metadata (id) VALUES ('Grant <b>writing</b> 10:30');" > "$APP/infra/database/schema.sql"
printf 'spring.cloud.azure.servicebus.entity-name=image-processing\n' > "$APP/web/src/main/resources/application.properties"
printf 'queue=image-processing-it\ncontainer=assets-it\n' > "$APP/web/src/test/resources/application-it.properties"
printf 'fixture-ca\n' > "$APP/roots.pem"
export PGSSLROOTCERT="$APP/roots.pem"
cd "$APP"
CALLS="$TEMPORARY/calls"
SAVED="$TEMPORARY/saved"
PASSED=0
CASE_NAME=success
ADMIN_ID=00000000-0000-0000-0000-00000000000a
jd_interactive() { [[ -z "${CI:-}" && "$CASE_NAME" != noninteractive ]]; }
read() {
    if [[ $# == 2 && "$1" == -r && "$2" == answer ]]; then
        if [[ "$CASE_NAME" == declined ]]; then answer=no; else answer=APPLY; fi
    else builtin read "$@"; fi
}
argument() {
    local name="$1"
    shift
    while (( $# )); do
        if [[ "$1" == "$name" ]]; then printf '%s\n' "$2"; return; fi
        shift
    done
}
azd() {
    printf 'azd %s\n' "$*" >> "$CALLS"
    [[ "$CASE_NAME" != env-failure ]] || { printf 'fixture azd failure\n' >&2; return 42; }
    if [[ "$1 $2" == 'env set' ]]; then printf '%s=%s\n' "$3" "$4" >> "$SAVED"; return 0; fi
    case "$3" in
        AZURE_SUBSCRIPTION_ID) printf 'subscription-fixture\n' ;;
        AZURE_ENV_NAME) printf 'env-fixture\n' ;;
        AZURE_RESOURCE_GROUP)
            case "$CASE_NAME" in
                tag-group|resource-group-tags|ambiguous-groups) printf 'ERROR: key not found\n' >&2; return 1 ;;
                *) printf 'rg-fixture\n' ;;
            esac ;;
        *) printf 'Unexpected azd lookup\n' >&2; return 99 ;;
    esac
}
az() {
    local call="$*" app id
    printf 'az %s\n' "$call" >> "$CALLS"
    [[ "$CASE_NAME" != query-failure ]] || { printf 'fixture query failure\n' >&2; return 42; }
    app=$(argument --name "$@")
    case "$call" in
        'account show '*) printf 'subscription-fixture\n' ;;
        'ad signed-in-user show '*)
            if [[ "$CASE_NAME" == wrong-admin ]]; then printf '00000000-0000-0000-0000-00000000000b\n'; else printf '%s\n' "$ADMIN_ID"; fi ;;
        'account get-access-token '*) [[ "$CASE_NAME" == empty-token ]] || printf 'fixture-secret-token\n' ;;
        'group list '*) [[ "$CASE_NAME" != tag-group ]] || printf 'rg-tagged\n' ;;
        'resource list '*)
            if [[ "$CASE_NAME" == resource-group-tags ]]; then printf 'rg-resources\nRG-RESOURCES\n'
            elif [[ "$CASE_NAME" == ambiguous-groups ]]; then printf 'rg-a\nrg-b\n'; fi ;;
        'containerapp list '*'env[].value'*)
            case "$CASE_NAME" in
                jdbc-server) printf '%s\n' 'jdbc:postgresql://pg-other.postgres.database.azure.com:5432/assets_manager?sslmode=require' web-client ;;
                multiple-servers-unreferenced|multiple-dbs-unreferenced) printf 'web-client\n' ;;
                *)
                    printf '%s\n' pg-fixture assets_manager web-client worker-client assets sb-fixture
                    [[ "$CASE_NAME" != entity-path ]] || printf '%s\n' 'Endpoint=sb://sb-fixture.servicebus.windows.net/;EntityPath=orders'
                    [[ "$CASE_NAME" != other-account ]] || printf '%s\n' 'https://stother.blob.core.windows.net/assets' ;;
            esac ;;
        'containerapp list '*)
            case "$CASE_NAME" in
                untagged-webs) printf 'web-fixture\tTrue\tNone\nother-web\tTrue\tNone\nworker-fixture\tNone\tworker\n' ;;
                tagged-webs) printf 'web-fixture\tTrue\tweb\nother-web\tTrue\tNone\nworker-fixture\tNone\tworker\n' ;;
                missing-worker) printf 'web-fixture\tTrue\tweb\n' ;;
                worker-ingress) printf 'web-fixture\tTrue\tweb\nworker-fixture\tFalse\tworker\n' ;;
                *) printf 'web-fixture\tTrue\tweb\nworker-fixture\tNone\tworker\n' ;;
            esac ;;
        'containerapp show '*userAssignedIdentities*)
            if [[ "$app" == web-fixture ]]; then
                case "$CASE_NAME" in
                    no-identity|system-identity|shared-system-identity) printf 'None\n' ;;
                    multi-identity|multi-identity-registry|multi-identity-ambiguous) printf '/ids/web\n/ids/acr\n' ;;
                    *) printf '/ids/web\n' ;;
                esac
            elif [[ "$CASE_NAME" == shared-identity ]]; then printf '/ids/web\n'
            elif [[ "$CASE_NAME" == system-identity || "$CASE_NAME" == shared-system-identity ]]; then printf 'None\n'
            else printf '/ids/worker\n'; fi ;;
        'containerapp show '*identity.principalId*)
            case "$CASE_NAME" in
                system-identity)
                    if [[ "$app" == web-fixture ]]; then printf 'web-system-principal\n'; else printf 'worker-system-principal\n'; fi ;;
                shared-system-identity) printf 'same-system-principal\n' ;;
                *) printf 'None\n' ;;
            esac ;;
        'containerapp show '*'env[].value'*)
            if [[ "$CASE_NAME" == multi-identity ]]; then printf 'pg-fixture\nweb-client\n'; else printf 'pg-fixture\n'; fi ;;
        'containerapp show '*registries*) [[ "$CASE_NAME" != multi-identity-registry ]] || printf '/ids/acr\n' ;;
        'identity show '*)
            id=$(argument --ids "$@")
            case "$id" in
                /ids/web) if [[ "$CASE_NAME" == empty-name ]]; then printf 'None\tweb-client\tweb-principal\n'; else printf 'web-identity\tweb-client\tweb-principal\n'; fi ;;
                /ids/worker) printf 'worker-identity\tworker-client\tworker-principal\n' ;;
                /ids/acr) printf 'acr-identity\tacr-client\tacr-principal\n' ;;
            esac ;;
        'postgres flexible-server list '*)
            printf 'pg-fixture\tpg-fixture.postgres.database.azure.com\n'
            case "$CASE_NAME" in
                multiple-servers*|jdbc-server) printf 'pg-other\tpg-other.postgres.database.azure.com\n' ;;
            esac ;;
        'postgres flexible-server db list '*)
            printf 'postgres\nazure_maintenance\nazure_sys\nassets_manager\n'
            case "$CASE_NAME" in multiple-dbs*) printf 'other_db\n' ;; esac ;;
        'postgres flexible-server microsoft-entra-admin list '*)
            if [[ "$CASE_NAME" == nested-admin ]]; then printf 'None\tNone\tadmin@example.test\t%s\n' "$ADMIN_ID"
            else printf 'admin@example.test\t%s\tNone\tNone\n' "$ADMIN_ID"; fi ;;
        *'firewall-rule list '*)
            if [[ "$CASE_NAME" == existing-rule ]]; then printf '203.0.113.7\t203.0.113.7\n'
            elif [[ "$CASE_NAME" == conflicting-rule ]]; then printf '203.0.113.1\t203.0.113.10\n'; fi ;;
        *'firewall-rule create '*) : ;;
        'servicebus namespace list '*) printf 'sb-fixture\thttps://sb-fixture.servicebus.windows.net:443/\n' ;;
        'servicebus queue list '*)
            case "$CASE_NAME" in
                entity-path) printf 'orders\norders-it\n' ;;
                single-queue) printf 'image-processing\n' ;;
                unreferenced-queues) printf 'a-queue\nb-queue\nc-queue\n' ;;
                *) printf 'image-processing\nimage-processing-it\n' ;;
            esac ;;
        'storage account list '*)
            printf 'stfixture\thttps://stfixture.blob.core.windows.net/\n'
            [[ "$CASE_NAME" != other-account ]] || printf 'stother\thttps://stother.blob.core.windows.net/\n' ;;
        'storage container-rm list '*)
            case "$CASE_NAME" in
                single-container) printf 'assets\n' ;;
                many-containers) printf 'assets\nfirst-test\nsecond-test\n' ;;
                *) printf 'assets\nassets-it\n' ;;
            esac ;;
        'containerapp show '*)
            if [[ "$CASE_NAME" == stale-revision ]]; then printf 'Succeeded\tlatest\tprevious\t'
            else printf 'Succeeded\tlatest\tlatest\t'; fi
            if [[ "$app" == web-fixture ]]; then
                if [[ "$CASE_NAME" == custom-port ]]; then printf 'True\t5000\tweb.example.test\n'; else printf 'True\t8080\tweb.example.test\n'; fi
            elif [[ "$CASE_NAME" == worker-ingress ]]; then printf 'False\t8080\tworker.internal.test\n'
            else printf 'None\tNone\tNone\n'; fi ;;
        'containerapp revision show '*)
            if [[ "$CASE_NAME" == unhealthy ]]; then printf 'True\tUnhealthy\tRunning\n'
            elif [[ "$CASE_NAME" == web-scaled-down && "$app" == web-fixture ]]; then printf 'True\tHealthy\tScaledToZero\n'
            elif [[ "$CASE_NAME" == worker-scaled-down && "$app" == worker-fixture ]]; then printf 'True\tHealthy\tScaledToZero\n'
            elif [[ "$CASE_NAME" == max-scale ]]; then printf 'True\tHealthy\tRunningAtMaxScale\n'
            elif [[ "$CASE_NAME" == degraded ]]; then printf 'True\tHealthy\tDegraded\n'
            else printf 'True\tHealthy\tRunning\n'; fi ;;
        'containerapp logs show '*) printf 'fixture system event\n' ;;
        *) printf 'Unexpected az call: %s\n' "$call" >&2; return 99 ;;
    esac
}
psql() {
    printf 'psql %s\n' "$*" >> "$CALLS"
    [[ "${PGPASSWORD:-}" == fixture-secret-token && "$PGSSLMODE" == verify-full && "$*" != *fixture-secret-token* ]] || return 99
    [[ "$CASE_NAME" != sql-failure ]] || return 42
}
curl() {
    local output=''
    printf 'curl %s\n' "$*" >> "$CALLS"
    [[ "$CASE_NAME" != download-failure && "$CASE_NAME" != http-failure ]] || return 42
    while (( $# )); do
        if [[ "$1" == --output ]]; then output="$2"; shift; fi
        shift
    done
    if [[ "$output" == /dev/null ]]; then
        case "$CASE_NAME" in
            http-redirect) printf '302 https://web.example.test/' ;;
            redirect-same-host) printf '200 https://web.example.test/storage' ;;
            redirect-other-host) printf '200 https://login.example.test/' ;;
            *) printf '200 https://web.example.test/' ;;
        esac
    else printf 'fixture DER\n' > "$output"; fi
}
openssl() {
    local output=''
    [[ "$CASE_NAME" != conversion-failure ]] || return 42
    while (( $# )); do
        if [[ "$1" == -out ]]; then output="$2"; shift; fi
        shift
    done
    printf '%s\n' '-----BEGIN CERTIFICATE-----' fixture '-----END CERTIFICATE-----' > "$output"
}
fail_test() {
    cat "$TEMPORARY/out" "$TEMPORARY/err" >&2 2>/dev/null || true
    printf 'FAILED: %s\n' "$1" >&2
    exit 1
}
run_case() {
    local expected="$1" result
    shift
    : > "$CALLS"
    set +e
    (jd_main "$@") > "$TEMPORARY/out" 2> "$TEMPORARY/err"
    result=$?
    set -e
    if [[ "$expected" == pass && "$result" != 0 || "$expected" == fail && "$result" == 0 ]]; then
        fail_test "$CASE_NAME / $*"
    fi
    if grep -q fixture-secret-token "$TEMPORARY/out" "$TEMPORARY/err" "$CALLS"; then fail_test 'token leaked'; fi
    PASSED=$((PASSED + 1))
}
expect() {
    grep -Eq -- "$2" "$1" || fail_test "$3"
    PASSED=$((PASSED + 1))
}
reject() {
    if grep -Eq -- "$2" "$1"; then fail_test "$3"; fi
    PASSED=$((PASSED + 1))
}
problems() {
    printf '%s\n' "$1" > "$TEMPORARY/check.sql"
    jd_sql_problems "$TEMPORARY/check.sql"
}

run_case pass info
expect "$TEMPORARY/err" 'Resource group: rg-fixture \(azd value AZURE_RESOURCE_GROUP\)' 'resource group from azd'
expect "$TEMPORARY/out" '^Web identity: web-identity$' 'web identity resolved'
expect "$TEMPORARY/out" '^Worker identity: worker-identity$' 'worker identity resolved'
expect "$TEMPORARY/out" '^Host: pg-fixture\.postgres\.database\.azure\.com$' 'server resolved'
expect "$TEMPORARY/out" '^Database: assets_manager$' 'database resolved'
expect "$TEMPORARY/out" '^Administrator: admin@example\.test$' 'administrator resolved'
reject "$CALLS" 'azd env get-value (POSTGRESQL|WEB_|WORKER_|SERVICE_BUS)' 'Modernize output names are not read'
CASE_NAME=tag-group; run_case pass info
expect "$TEMPORARY/err" 'Resource group: rg-tagged' 'resource group from tag'
CASE_NAME=resource-group-tags; run_case pass info
expect "$TEMPORARY/err" 'Resource group: rg-resources' 'resource group from tagged resources'
CASE_NAME=ambiguous-groups; run_case fail info
expect "$TEMPORARY/err" '--resource-group' 'ambiguous resource groups suggest the option'
run_case pass info --resource-group rg-explicit
expect "$TEMPORARY/err" 'Resource group: rg-explicit \(--resource-group\)' 'resource group option wins'
for CASE_NAME in env-failure query-failure no-identity shared-identity shared-system-identity empty-name untagged-webs missing-worker \
    multi-identity-ambiguous wrong-admin multiple-servers-unreferenced multiple-dbs-unreferenced; do
    run_case fail info
done
CASE_NAME=system-identity; run_case pass info
expect "$TEMPORARY/out" '^Web identity: web-fixture$' 'system-assigned web identity uses app name'
expect "$TEMPORARY/out" '^Worker identity: worker-fixture$' 'system-assigned worker identity uses app name'
CASE_NAME=system-identity; run_case pass users
expect "$CALLS" 'psql .*--set web_identity_name=web-fixture --set worker_identity_name=worker-fixture --set web_identity_object_id=web-system-principal --set worker_identity_object_id=worker-system-principal' 'system-assigned identities passed to psql'
CASE_NAME=untagged-webs; run_case pass info --web-app web-fixture
CASE_NAME=tagged-webs; run_case pass info
expect "$TEMPORARY/out" '^Web app: web-fixture$' 'azd-service-name tag narrows external apps'
CASE_NAME=multi-identity; run_case pass info
expect "$TEMPORARY/out" '^Web identity: web-identity$' 'client ID in app settings selects identity'
CASE_NAME=multi-identity-registry; run_case pass info
expect "$TEMPORARY/out" '^Web identity: web-identity$' 'registry-only identity is skipped'
CASE_NAME=jdbc-server; run_case pass info
expect "$TEMPORARY/out" '^Host: pg-other\.postgres\.database\.azure\.com$' 'server referenced by JDBC URL'
CASE_NAME=multiple-servers-unreferenced; run_case pass info --server pg-other
expect "$TEMPORARY/out" '^Server: pg-other$' 'server option wins'
CASE_NAME=multiple-dbs; run_case pass info
expect "$TEMPORARY/out" '^Database: assets_manager$' 'database referenced by app settings'
CASE_NAME=multiple-dbs-unreferenced; run_case pass info --database other_db
expect "$TEMPORARY/out" '^Database: other_db$' 'database option wins'
CASE_NAME=nested-admin; run_case pass info
CASE_NAME=success
run_case fail info --bogus value
run_case fail info --server
run_case fail unknown-action

for ip in '' 0.0.0.0 255.255.255.255 256.1.1.1 1.2.3 1.2.3.04 ::1; do run_case fail firewall --client-ip "$ip"; done
for CASE_NAME in declined noninteractive conflicting-rule; do
    run_case fail firewall --client-ip 203.0.113.7
    reject "$CALLS" 'firewall-rule create' "no firewall change: $CASE_NAME"
done
CASE_NAME=success; run_case pass firewall --client-ip 203.0.113.7
expect "$CALLS" 'firewall-rule create .*--server-name pg-fixture .*--start-ip-address 203\.0\.113\.7 --end-ip-address 203\.0\.113\.7' 'single IP on discovered server'
CASE_NAME=existing-rule; run_case pass firewall --client-ip 203.0.113.7
reject "$CALLS" 'firewall-rule create' 'existing rule does not mutate'
CASE_NAME=success
CI=1 run_case fail firewall --client-ip 203.0.113.8

run_case pass users
expect "$CALLS" 'psql .*--pset pager=off .*--dbname postgres .*--set web_identity_object_id=web-principal .*--set verify_schema=false --file .*java-db-users\.sql --file .*java-db-permissions\.sql$' 'users phase runs workshop SQL with pager off'
run_case pass schema
expect "$CALLS" 'psql .*--pset pager=off .*--dbname assets_manager .*--set verify_schema=true --file infra/database/schema\.sql --file .*java-db-grants\.sql --file .*java-db-permissions\.sql$' 'schema phase runs app SQL, grants and verification with pager off'
for CASE_NAME in sql-failure empty-token wrong-admin declined noninteractive; do run_case fail schema; done
CASE_NAME=declined; run_case fail users
reject "$CALLS" '^psql ' 'declined SQL does not run psql'
CASE_NAME=success
printf '%s\n' '\set ON_ERROR_STOP on' "SELECT * FROM pgaadauth_create_principal('<WEB_MANAGED_IDENTITY_NAME>', false, false);" > infra/database/principals.sql
printf '%s\n' 'CREATE TABLE IF NOT EXISTS image_metadata (id varchar(255));' 'GRANT SELECT ON image_metadata TO "<WEB_MANAGED_IDENTITY_NAME>";' > infra/database/init.sql
run_case pass schema
expect "$TEMPORARY/err" 'Skipped SQL infra/database/init\.sql: placeholder <WEB_MANAGED_IDENTITY_NAME>, permission statement' 'invalid Modernize SQL is skipped'
expect "$CALLS" '--file infra/database/schema\.sql --file' 'remaining valid SQL runs'
printf '%s\n' "INSERT INTO image_metadata (id) VALUES ('seed');" > infra/database/seed.sql
run_case fail schema
expect "$TEMPORARY/err" '--sql-path' 'multiple SQL files require an order'
run_case pass schema --sql-path infra/database/seed.sql --sql-path infra/database/schema.sql
expect "$CALLS" '--file infra/database/seed\.sql --file infra/database/schema\.sql --file' 'sql-path keeps the requested order'
rm -rf infra
mkdir -p infra/db
printf '%s\n' "INSERT INTO image_metadata (id) VALUES ('seed');" > infra/db/002-seed.sql
printf '%s\n' 'CREATE TABLE IF NOT EXISTS image_metadata (id varchar(255));' > infra/db/001-schema.sql
run_case pass schema
expect "$CALLS" '--file infra/db/001-schema\.sql --file infra/db/002-seed\.sql --file' 'numbered SQL files run in order'
run_case fail schema --sql-path infra/database/init.sql
printf 'GRANT ALL ON image_metadata TO PUBLIC;\n' > grant.sql
run_case fail schema --sql-path grant.sql
expect "$TEMPORARY/err" 'workshop step 5' 'rejected SQL explains the step'
reject "$CALLS" '^psql ' 'rejected SQL does not run psql'
rm -rf infra
run_case fail schema
expect "$TEMPORARY/err" 'No SQL files were found under infra/' 'missing SQL is reported'

[[ -z "$(problems "CREATE TABLE a (id int);
-- GRANT ALL TO x
/* CREATE USER x */ INSERT INTO a VALUES ('DROP TABLE a; <b>bold</b> 10:30 :support');
SELECT now()::date;")" ]] || fail_test 'comments, strings, casts and HTML are allowed'
[[ -z "$(problems "\\set ON_ERROR_STOP on
\\echo 'Creating tables'
CREATE TABLE a (id int);")" ]] || fail_test 'ON_ERROR_STOP and echo are allowed'
PASSED=$((PASSED + 2))
check_problem() {
    problems "$1" | grep -Fxq -- "$2" || fail_test "$3"
    PASSED=$((PASSED + 1))
}
check_problem 'GRANT SELECT ON a TO "<WEB_MANAGED_IDENTITY_NAME>";' 'placeholder <WEB_MANAGED_IDENTITY_NAME>' 'placeholder rejected'
check_problem "SELECT * FROM pgaadauth_create_principal('web', false, false);" 'Microsoft Entra principal management' 'Entra principal creation rejected'
check_problem "CREATE
  ROLE app;" 'user or role management' 'role creation across lines rejected'
check_problem 'grant select on a to b;' 'permission statement' 'lowercase grant rejected'
check_problem 'DROP TABLE IF EXISTS a;' 'destructive or database-level statement' 'drop table rejected'
check_problem 'TRUNCATE a;' 'destructive or database-level statement' 'truncate rejected'
check_problem 'CREATE SCHEMA app;' 'schema creation; use the public schema' 'schema creation rejected'
check_problem "SELECT :'web_identity_name';" 'psql variable' 'quoted psql variable rejected'
check_problem 'CREATE TABLE :table_name (id int);' 'psql variable' 'bare psql variable rejected'
check_problem '\connect app' 'psql meta-command' 'connect meta-command rejected'
check_problem 'SELECT 1 \gset' 'psql meta-command' 'inline meta-command rejected'

: > "$SAVED"
run_case pass it-targets
for expected in AZURE_IT_PG_HOST=pg-fixture.postgres.database.azure.com AZURE_IT_PG_DATABASE=assets_manager \
    AZURE_IT_BLOB_ENDPOINT=https://stfixture.blob.core.windows.net AZURE_IT_BLOB_CONTAINER=assets-it \
    AZURE_IT_SERVICEBUS_NAMESPACE=sb-fixture.servicebus.windows.net AZURE_IT_SERVICEBUS_QUEUE=image-processing-it \
    AZURE_IT_APP_SERVICEBUS_NAMESPACE=sb-fixture.servicebus.windows.net AZURE_IT_APP_SERVICEBUS_QUEUE=image-processing; do
    grep -Fxq -- "$expected" "$SAVED" || fail_test "saved $expected"
    PASSED=$((PASSED + 1))
done
[[ "$(grep -c '' "$SAVED")" == 8 ]] || fail_test 'eight integration test values saved'
CASE_NAME=tag-group; : > "$SAVED"; run_case pass it-targets
grep -Fxq AZURE_RESOURCE_GROUP=rg-tagged "$SAVED" && [[ "$(grep -c '' "$SAVED")" == 9 ]] || fail_test 'discovered resource group saved when azd lacks it'
PASSED=$((PASSED + 1))
CASE_NAME=success
for CASE_NAME in declined noninteractive; do
    : > "$SAVED"
    run_case fail it-targets
    [[ ! -s "$SAVED" ]] || fail_test "no IT values saved: $CASE_NAME"
done
CASE_NAME=entity-path; : > "$SAVED"; run_case pass it-targets
grep -Fxq AZURE_IT_APP_SERVICEBUS_QUEUE=orders "$SAVED" && grep -Fxq AZURE_IT_SERVICEBUS_QUEUE=orders-it "$SAVED" || fail_test 'app queue from settings'
CASE_NAME=single-queue; run_case fail it-targets
expect "$TEMPORARY/err" '--test-queue' 'missing test queue suggests the option'
run_case fail it-targets --test-queue image-processing
CASE_NAME=unreferenced-queues; run_case fail it-targets
expect "$TEMPORARY/err" '--app-queue' 'unreferenced queues suggest the option'
: > "$SAVED"; run_case pass it-targets --app-queue a-queue --test-queue c-queue
grep -Fxq AZURE_IT_APP_SERVICEBUS_QUEUE=a-queue "$SAVED" && grep -Fxq AZURE_IT_SERVICEBUS_QUEUE=c-queue "$SAVED" || fail_test 'queue options win'
CASE_NAME=single-container; : > "$SAVED"; run_case pass it-targets
grep -Fxq AZURE_IT_BLOB_CONTAINER=assets "$SAVED" || fail_test 'single container is shared'
expect "$TEMPORARY/err" 'WARN.*share the application container assets' 'shared container warning'
CASE_NAME=many-containers; run_case fail it-targets
: > "$SAVED"; run_case pass it-targets --blob-container second-test
grep -Fxq AZURE_IT_BLOB_CONTAINER=second-test "$SAVED" || fail_test 'Blob container option wins'
CASE_NAME=other-account; : > "$SAVED"; run_case pass it-targets
grep -Fxq AZURE_IT_BLOB_ENDPOINT=https://stother.blob.core.windows.net "$SAVED" || fail_test 'storage account referenced by app settings'
PASSED=$((PASSED + 5))

for CASE_NAME in stale-revision unhealthy worker-ingress http-failure http-redirect redirect-other-host worker-scaled-down degraded; do run_case fail status; done
for CASE_NAME in success web-scaled-down max-scale redirect-same-host custom-port; do run_case pass status; done
expect "$TEMPORARY/err" 'target port 5000' 'non-8080 target port accepted'
expect "$CALLS" '^curl .*--max-time 30 --retry 5 --retry-delay 10 ' 'web check retries while the app starts'
reject "$CALLS" 'logs show.*--follow' 'logs are bounded'

CASE_NAME=success
run_case pass certificate
certificate_path=$(cat "$TEMPORARY/out")
[[ -s "$certificate_path" && "$(grep -c 'BEGIN CERTIFICATE' "$certificate_path")" == 2 ]] || fail_test 'two roots in PEM bundle'
[[ "$(wc -l < "$TEMPORARY/out" | tr -d ' ')" == 1 ]] || fail_test 'certificate stdout is one path'
rm -- "$certificate_path"
rmdir -- "${certificate_path%/*}"
for CASE_NAME in download-failure conversion-failure; do
    run_case fail certificate
    [[ ! -s "$TEMPORARY/out" ]] || fail_test "no certificate path: $CASE_NAME"
done
[[ -z "$(ls -A "$TMPDIR")" ]] || fail_test 'temporary files cleaned'
printf 'PASS: %s Java deployment helper cases (mocked tools only)\n' "$PASSED"
