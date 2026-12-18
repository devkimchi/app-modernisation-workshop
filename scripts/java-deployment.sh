#!/usr/bin/env bash

# Java deployment helpers. Values are discovered from azd and Azure resources
# instead of relying on Bicep output names, which change between Modernize runs.

jd_message() { workshop_status_printf '%s\n' "[$1] $2" >&2; }
jd_fail() { jd_message FAIL "$*"; return 1; }
jd_require() { command -v "$1" >/dev/null 2>&1 || jd_fail "Required tool not found: $1"; }

jd_tool() {
    local tool="$1" result
    shift
    "$tool" "$@" || { result=$?; jd_message FAIL "$tool failed (exit code $result)."; return "$result"; }
}

jd_clean() { sed -e 's/[[:space:]]*$//' -e '/^$/d' -e '/^None$/d'; }

jd_count() {
    if [[ -z "$1" ]]; then printf '0\n'; else grep -c '' <<< "$1"; fi
}

jd_join() { paste -s -d ',' - <<< "$1" | sed 's/,/, /g'; }
jd_lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
jd_contains_line() { [[ -n "$1" ]] && grep -Fixq -- "$1" <<< "$2"; }
jd_ere() { printf '%s' "$1" | sed 's/[].[*^$+?(){}|]/\\&/g'; }

jd_value() {
    local value
    value=$(jd_tool azd env get-value "$1") || return
    case "$value" in
        ''|*$'\n'*|*$'\r'*) jd_fail "Missing or multiline azd value: $1"; return 1 ;;
    esac
    printf '%s\n' "$value"
}

jd_optional_value() {
    local value
    value=$(azd env get-value "$1" 2>/dev/null) || return 0
    case "$value" in *$'\n'*|*$'\r'*) return 0 ;; esac
    printf '%s\n' "$value"
}

jd_select() {
    local kind="$1" parameter="$2" source="$3" items count
    items=$(jd_clean <<< "$4" | LC_ALL=C sort -fu)
    count=$(jd_count "$items")
    if [[ "$count" == 1 ]]; then printf '%s\n' "$items"; return 0; fi
    if [[ "$count" == 0 ]]; then jd_fail "No $kind was found ($source). Specify it with $parameter."; return 1; fi
    jd_fail "Multiple $kind candidates were found ($source): $(jd_join "$items"). Specify one with $parameter."
}

jd_context() {
    local source tag groups
    [[ -f azure.yaml ]] || { jd_fail 'Run this helper from the application root containing azure.yaml.'; return 1; }
    jd_require azd && jd_require az || return
    export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=no
    export AZURE_AUTO_UPGRADE_ENABLE=false
    JD_SUBSCRIPTION=$(jd_value AZURE_SUBSCRIPTION_ID) || return
    JD_ENVIRONMENT=$(jd_value AZURE_ENV_NAME) || return
    jd_tool az account show --subscription "$JD_SUBSCRIPTION" --query id --output tsv >/dev/null || return
    JD_AZD_GROUP=$(jd_optional_value AZURE_RESOURCE_GROUP)
    if [[ -n "${JD_OPT_RESOURCE_GROUP:-}" ]]; then
        JD_GROUP="$JD_OPT_RESOURCE_GROUP"
        source=--resource-group
    elif [[ -n "$JD_AZD_GROUP" ]]; then
        JD_GROUP="$JD_AZD_GROUP"
        source='azd value AZURE_RESOURCE_GROUP'
    else
        tag="azd-env-name=$JD_ENVIRONMENT"
        source="resource group tag $tag"
        groups=$(jd_tool az group list --subscription "$JD_SUBSCRIPTION" --tag "$tag" --query '[].name' --output tsv) || return
        if [[ -z "$(jd_clean <<< "$groups")" ]]; then
            source="resources tagged $tag"
            groups=$(jd_tool az resource list --subscription "$JD_SUBSCRIPTION" --tag "$tag" --query '[].resourceGroup' --output tsv) || return
        fi
        JD_GROUP=$(jd_select 'resource group' --resource-group "$source" "$groups") || return
    fi
    jd_message INFO "Subscription: $JD_SUBSCRIPTION / Environment: $JD_ENVIRONMENT / Resource group: $JD_GROUP ($source)"
}

jd_interactive() { [[ -z "${CI:-}" && -t 0 && -t 1 ]]; }

jd_confirm() {
    local answer
    jd_interactive || { jd_fail 'Changes require an interactive terminal; CI/noninteractive execution is not allowed.'; return 1; }
    jd_message WARN "$1"
    printf '%s' 'Type APPLY to continue: ' >&2
    IFS= read -r answer || return 1
    [[ "$answer" == APPLY ]] || { jd_fail 'Cancelled; no change was requested.'; return 1; }
}

jd_ipv4() {
    local part
    local -a parts
    [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
    IFS=. read -r -a parts <<< "$1"
    for part in "${parts[@]}"; do
        [[ ${#part} -le 3 && ( "$part" == 0 || "$part" != 0* ) ]] || return 1
        (( 10#$part <= 255 )) || return 1
    done
    [[ "$1" != 0.0.0.0 && "$1" != 255.255.255.255 ]]
}

jd_load_apps() {
    [[ -z "${JD_APPS_LOADED:-}" ]] || return 0
    JD_APPS=$(jd_tool az containerapp list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --query '[].[name,properties.configuration.ingress.external,tags."azd-service-name"]' --output tsv) || return
    JD_APPS_LOADED=1
}

jd_load_reference_values() {
    [[ -z "${JD_REFERENCES_LOADED:-}" ]] || return 0
    JD_REFERENCE_VALUES=$(jd_tool az containerapp list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --query '[].properties.template.containers[].env[].value' --output tsv) || return
    JD_REFERENCE_VALUES=$(jd_clean <<< "$JD_REFERENCE_VALUES")
    JD_REFERENCES_LOADED=1
}

jd_referenced() {
    local kind="$1" name escaped pattern
    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        escaped=$(jd_ere "$name")
        case "$kind" in
            host) pattern="^${escaped}\$|(^|[^A-Za-z0-9-])${escaped}\\." ;;
            database) pattern="(^|[/=])${escaped}(\$|[?&;])" ;;
            queue) pattern="^${escaped}\$|EntityPath=${escaped}(\$|;)" ;;
            container) pattern="^${escaped}\$|^https?://[^/]+/${escaped}(/|\$|[?])" ;;
        esac
        if LC_ALL=C grep -Eiq -- "$pattern" <<< "$3"; then printf '%s\n' "$name"; fi
    done <<< "$2"
}

jd_source_names() {
    local name pattern
    while IFS= read -r name; do
        [[ -n "$name" ]] || continue
        pattern="(^|[^A-Za-z0-9_.-])$(jd_ere "$name")([^A-Za-z0-9_.-]|\$)"
        if LC_ALL=C grep -rIqiE \
            --include='*.java' --include='*.kt' --include='*.kts' --include='*.groovy' --include='*.properties' \
            --include='*.yml' --include='*.yaml' --include='*.json' --include='*.xml' --include='*.cs' \
            --include='*.config' --include='*.cshtml' --include='*.razor' --include='*.js' --include='*.ts' \
            --include='*.py' --include='*.go' \
            --exclude-dir=.git --exclude-dir=.github --exclude-dir=.azure --exclude-dir=.vs --exclude-dir=.vscode \
            --exclude-dir=.idea --exclude-dir=.mvn --exclude-dir=.gradle --exclude-dir=infra --exclude-dir=scripts \
            --exclude-dir=docs --exclude-dir=node_modules --exclude-dir=target --exclude-dir=bin --exclude-dir=obj \
            --exclude-dir=packages --exclude-dir=TestResults --exclude-dir=build --exclude-dir=out --exclude-dir=test \
            --exclude-dir=tests --exclude-dir=testdata --exclude-dir='*Test' --exclude-dir='*Tests' \
            -e "$pattern" . 2>/dev/null; then
            printf '%s\n' "$name"
        fi
    done <<< "$1"
}

jd_resolve_app() {
    local role="$1" requested option source rows tagged name
    if [[ "$role" == web ]]; then requested="${JD_OPT_WEB_APP:-}"; option=--web-app
    else requested="${JD_OPT_WORKER_APP:-}"; option=--worker-app; fi
    jd_load_apps || return
    if [[ -n "$requested" ]]; then
        jd_contains_line "$requested" "$(cut -f1 <<< "$JD_APPS")" || { jd_fail "Container App $requested was not found in resource group $JD_GROUP."; return 1; }
        name="$requested"
        source="$option"
    else
        if [[ "$role" == web ]]; then
            rows=$(LC_ALL=C awk -F '\t' 'tolower($2) == "true"' <<< "$JD_APPS")
            source='external ingress'
        else
            rows=$(LC_ALL=C awk -F '\t' 'NF && tolower($2) != "true"' <<< "$JD_APPS")
            source='no external ingress'
        fi
        if [[ "$(jd_count "$rows")" -gt 1 ]]; then
            tagged=$(LC_ALL=C awk -F '\t' '$3 != "" && $3 != "None"' <<< "$rows")
            if [[ -n "$tagged" ]]; then rows="$tagged"; source="$source and azd-service-name tag"; fi
        fi
        name=$(jd_select "$role Container App" "$option" "$source" "$(cut -f1 <<< "$rows")") || return
    fi
    jd_message INFO "$role app: $name ($source)"
    printf '%s\n' "$name"
}

jd_identity() {
    local app="$1" ids id row rows='' selected='' values name client principal system_principal source='only user-assigned identity'
    ids=$(jd_tool az containerapp show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" \
        --query 'identity.userAssignedIdentities && keys(identity.userAssignedIdentities)' --output tsv) || return
    ids=$(jd_clean <<< "$ids")
    if [[ -z "$ids" ]]; then
        system_principal=$(jd_tool az containerapp show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" \
            --query 'identity.principalId' --output tsv) || return
        system_principal=$(jd_clean <<< "$system_principal")
        if [[ -n "$system_principal" && "$system_principal" != *$'\n'* ]]; then
            jd_message INFO "$app identity: $app (system-assigned identity)"
            printf '%s\t%s\t%s\t%s\n' "$app" '-' "$system_principal" "system:$app"
            return 0
        fi
        jd_fail "$app has no user-assigned or system-assigned managed identity."
        return 1
    fi
    while IFS= read -r id; do
        row=$(jd_tool az identity show --ids "$id" --query '[[name,clientId,principalId]]' --output tsv < /dev/null) || return
        IFS=$'\t' read -r name client principal <<< "$row"
        if [[ -z "$name" || -z "$client" || -z "$principal" || "$name" == None || "$client" == None || "$principal" == None || "$row" == *$'\n'* ]]; then
            jd_fail "Could not read managed identity: $id"
            return 1
        fi
        rows="$rows$name"$'\t'"$client"$'\t'"$principal"$'\t'"$id"$'\n'
    done <<< "$ids"
    rows=$(jd_clean <<< "$rows")
    if [[ "$(jd_count "$rows")" -gt 1 ]]; then
        values=$(jd_tool az containerapp show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" \
            --query 'properties.template.containers[].env[].value' --output tsv) || return
        while IFS=$'\t' read -r name client principal id; do
            [[ -n "$name" ]] || continue
            if jd_contains_line "$client" "$values"; then selected="$selected$name"$'\t'"$client"$'\t'"$principal"$'\t'"$id"$'\n'; fi
        done <<< "$rows"
        source='client ID in the app environment'
        if [[ "$(jd_count "$(jd_clean <<< "$selected")")" != 1 ]]; then
            values=$(jd_tool az containerapp show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" \
                --query 'properties.configuration.registries[].identity' --output tsv) || return
            selected=''
            while IFS=$'\t' read -r name client principal id; do
                [[ -n "$name" ]] || continue
                if ! jd_contains_line "$id" "$values"; then selected="$selected$name"$'\t'"$client"$'\t'"$principal"$'\t'"$id"$'\n'; fi
            done <<< "$rows"
            source='identity not used only for registry pulls'
        fi
        selected=$(jd_clean <<< "$selected")
        if [[ "$(jd_count "$selected")" != 1 ]]; then
            jd_fail "$app has multiple user-assigned identities ($(jd_join "$(cut -f1 <<< "$rows")")) and none is uniquely referenced by its environment variables."
            return 1
        fi
        rows="$selected"
    fi
    jd_message INFO "$app identity: $(cut -f1 <<< "$rows") ($source)"
    printf '%s\n' "$rows"
}

jd_signed_in_user() {
    local id
    id=$(jd_tool az ad signed-in-user show --query id --output tsv) || return
    [[ "$id" =~ ^[0-9A-Fa-f-]{36}$ ]] || { jd_fail 'Could not read the signed-in Azure CLI user. Sign in with az login using a user account.'; return 1; }
    printf '%s\n' "$id"
}

jd_resolve_server() {
    local rows names name source referenced
    rows=$(jd_tool az postgres flexible-server list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --query '[].[name,fullyQualifiedDomainName]' --output tsv) || return
    names=$(cut -f1 <<< "$rows" | jd_clean)
    if [[ -n "${JD_OPT_SERVER:-}" ]]; then
        jd_contains_line "$JD_OPT_SERVER" "$names" || { jd_fail "PostgreSQL server $JD_OPT_SERVER was not found in resource group $JD_GROUP."; return 1; }
        name="$JD_OPT_SERVER"
        source=--server
    else
        source='only PostgreSQL server in the resource group'
        if [[ "$(jd_count "$names")" -gt 1 ]]; then
            jd_load_reference_values || return
            referenced=$(jd_referenced host "$names" "$JD_REFERENCE_VALUES")
            if [[ -n "$referenced" ]]; then names="$referenced"; source='referenced by Container App settings'; fi
        fi
        name=$(jd_select 'PostgreSQL server' --server "$source" "$names") || return
    fi
    JD_SERVER="$name"
    JD_HOST=$(LC_ALL=C awk -F '\t' -v name="$name" 'tolower($1) == tolower(name) { print $2; exit }' <<< "$rows")
    [[ "$JD_HOST" =~ ^[A-Za-z0-9.-]+$ ]] || { jd_fail "Invalid PostgreSQL server FQDN: $name"; return 1; }
    jd_message INFO "PostgreSQL server: $name ($source)"
}

jd_resolve_database() {
    local names source referenced
    names=$(jd_tool az postgres flexible-server db list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --server-name "$JD_SERVER" --query '[].name' --output tsv) || return
    names=$(jd_clean <<< "$names" | grep -Fvix -e postgres -e azure_maintenance -e azure_sys -e template0 -e template1 || true)
    if [[ -n "${JD_OPT_DATABASE:-}" ]]; then
        jd_contains_line "$JD_OPT_DATABASE" "$names" || { jd_fail "Application database $JD_OPT_DATABASE was not found on the server."; return 1; }
        JD_DATABASE="$JD_OPT_DATABASE"
        source=--database
    else
        source='only application database on the server'
        if [[ "$(jd_count "$names")" -gt 1 ]]; then
            jd_load_reference_values || return
            referenced=$(jd_referenced database "$names" "$JD_REFERENCE_VALUES")
            if [[ -n "$referenced" ]]; then names="$referenced"; source='referenced by Container App settings'; fi
        fi
        JD_DATABASE=$(jd_select 'application database' --database "$source" "$names") || return
    fi
    jd_message INFO "Database: $JD_DATABASE ($source)"
}

jd_resolve_admin() {
    local rows signed_in name id nested_name nested_id names=''
    rows=$(jd_tool az postgres flexible-server microsoft-entra-admin list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --server-name "$JD_SERVER" --query '[].[principalName,objectId,properties.principalName,properties.objectId]' --output tsv) || return
    signed_in=$(jd_signed_in_user) || return
    JD_ADMIN=''
    while IFS=$'\t' read -r name id nested_name nested_id; do
        [[ -n "$name" ]] || continue
        if [[ "$name" == None ]]; then name="$nested_name"; fi
        if [[ "$id" == None ]]; then id="$nested_id"; fi
        names="$names$name"$'\n'
        if [[ "$name" != None && "$(jd_lower "$id")" == "$(jd_lower "$signed_in")" ]]; then JD_ADMIN="$name"; fi
    done <<< "$rows"
    if [[ -z "$JD_ADMIN" ]]; then
        names=$(jd_clean <<< "$names")
        if [[ -n "$names" ]]; then names=$(jd_join "$names"); else names=none; fi
        jd_fail "The signed-in Azure CLI user is not a Microsoft Entra administrator of $JD_SERVER (administrators: $names)."
        return 1
    fi
    jd_message INFO "Administrator: $JD_ADMIN (signed-in Azure CLI user)"
}

jd_db_info() {
    local row
    jd_load_apps || return
    JD_WEB_APP=$(jd_resolve_app web) || return
    JD_WORKER_APP=$(jd_resolve_app worker) || return
    row=$(jd_identity "$JD_WEB_APP") || return
    IFS=$'\t' read -r JD_WEB_IDENTITY JD_WEB_CLIENT JD_WEB_PRINCIPAL JD_WEB_IDENTITY_ID <<< "$row"
    row=$(jd_identity "$JD_WORKER_APP") || return
    IFS=$'\t' read -r JD_WORKER_IDENTITY JD_WORKER_CLIENT JD_WORKER_PRINCIPAL JD_WORKER_IDENTITY_ID <<< "$row"
    if [[ "$(jd_lower "$JD_WEB_IDENTITY_ID")" == "$(jd_lower "$JD_WORKER_IDENTITY_ID")" || "$(jd_lower "$JD_WEB_PRINCIPAL")" == "$(jd_lower "$JD_WORKER_PRINCIPAL")" ]]; then
        jd_fail 'The web and worker apps must use different managed identities because their database permissions differ.'
        return 1
    fi
    jd_resolve_server || return
    jd_resolve_database || return
    jd_resolve_admin || return
    printf 'Server: %s\nHost: %s\nDatabase: %s\nAdministrator: %s\nWeb app: %s\nWeb identity: %s\nWorker app: %s\nWorker identity: %s\n' \
        "$JD_SERVER" "$JD_HOST" "$JD_DATABASE" "$JD_ADMIN" "$JD_WEB_APP" "$JD_WEB_IDENTITY" "$JD_WORKER_APP" "$JD_WORKER_IDENTITY"
}

jd_resolve_servicebus() {
    local rows names name source referenced endpoint queues others
    rows=$(jd_tool az servicebus namespace list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --query '[].[name,serviceBusEndpoint]' --output tsv) || return
    names=$(cut -f1 <<< "$rows" | jd_clean)
    jd_load_reference_values || return
    if [[ -n "${JD_OPT_SERVICEBUS_NAMESPACE:-}" ]]; then
        jd_contains_line "$JD_OPT_SERVICEBUS_NAMESPACE" "$names" || { jd_fail "Service Bus namespace $JD_OPT_SERVICEBUS_NAMESPACE was not found in resource group $JD_GROUP."; return 1; }
        name="$JD_OPT_SERVICEBUS_NAMESPACE"
        source=--servicebus-namespace
    else
        source='only namespace in the resource group'
        if [[ "$(jd_count "$names")" -gt 1 ]]; then
            referenced=$(jd_referenced host "$names" "$JD_REFERENCE_VALUES")
            if [[ -n "$referenced" ]]; then names="$referenced"; source='referenced by Container App settings'; fi
        fi
        name=$(jd_select 'Service Bus namespace' --servicebus-namespace "$source" "$names") || return
    fi
    endpoint=$(LC_ALL=C awk -F '\t' -v name="$name" 'tolower($1) == tolower(name) { print $2; exit }' <<< "$rows")
    JD_SERVICEBUS_FQDN=$(sed -e 's#^[A-Za-z][A-Za-z0-9+.-]*://##' -e 's#[:/].*$##' <<< "$endpoint")
    if [[ "$endpoint" != *://* || ! "$JD_SERVICEBUS_FQDN" =~ ^[A-Za-z0-9.-]+$ ]]; then
        jd_fail "Service Bus namespace $name returned no valid endpoint."
        return 1
    fi
    jd_message INFO "Service Bus namespace: $name ($source)"
    queues=$(jd_tool az servicebus queue list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --namespace-name "$name" --query '[].name' --output tsv) || return
    queues=$(jd_clean <<< "$queues")
    if [[ -n "${JD_OPT_APP_QUEUE:-}" ]]; then
        jd_contains_line "$JD_OPT_APP_QUEUE" "$queues" || { jd_fail "Queue $JD_OPT_APP_QUEUE was not found in $name."; return 1; }
        JD_APP_QUEUE="$JD_OPT_APP_QUEUE"
        source=--app-queue
    else
        referenced=$(jd_referenced queue "$queues" "$JD_REFERENCE_VALUES")
        source='referenced by Container App settings'
        if [[ -z "$referenced" ]]; then
            referenced=$(jd_source_names "$queues")
            source='referenced by application source'
        fi
        if [[ -z "$referenced" && "$(jd_count "$queues")" == 1 ]]; then
            referenced="$queues"
            source='only queue in the namespace'
        fi
        if [[ -z "$referenced" ]]; then source='not referenced by Container App settings or application source'; fi
        JD_APP_QUEUE=$(jd_select 'application queue' --app-queue "$source" "$referenced") || return
    fi
    jd_message INFO "Application queue: $JD_APP_QUEUE ($source)"
    if [[ -n "${JD_OPT_TEST_QUEUE:-}" ]]; then
        jd_contains_line "$JD_OPT_TEST_QUEUE" "$queues" || { jd_fail "Queue $JD_OPT_TEST_QUEUE was not found in $name."; return 1; }
        JD_TEST_QUEUE="$JD_OPT_TEST_QUEUE"
        source=--test-queue
    else
        others=$(grep -Fvix -- "$JD_APP_QUEUE" <<< "$queues" || true)
        JD_TEST_QUEUE=$(jd_select 'test-only queue' --test-queue "queues other than $JD_APP_QUEUE in $name" "$others") || return
        source='only other queue in the namespace'
    fi
    if [[ "$(jd_lower "$JD_TEST_QUEUE")" == "$(jd_lower "$JD_APP_QUEUE")" ]]; then
        jd_fail "The test queue must differ from the application queue ($JD_APP_QUEUE)."
        return 1
    fi
    jd_message INFO "Test queue: $JD_TEST_QUEUE ($source)"
}

jd_resolve_blob() {
    local rows names name source referenced endpoint containers container used unused=''
    rows=$(jd_tool az storage account list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --query '[].[name,primaryEndpoints.blob]' --output tsv) || return
    names=$(cut -f1 <<< "$rows" | jd_clean)
    jd_load_reference_values || return
    if [[ -n "${JD_OPT_STORAGE_ACCOUNT:-}" ]]; then
        jd_contains_line "$JD_OPT_STORAGE_ACCOUNT" "$names" || { jd_fail "Storage account $JD_OPT_STORAGE_ACCOUNT was not found in resource group $JD_GROUP."; return 1; }
        name="$JD_OPT_STORAGE_ACCOUNT"
        source=--storage-account
    else
        source='only storage account in the resource group'
        if [[ "$(jd_count "$names")" -gt 1 ]]; then
            referenced=$(jd_referenced host "$names" "$JD_REFERENCE_VALUES")
            if [[ -n "$referenced" ]]; then names="$referenced"; source='referenced by Container App settings'; fi
        fi
        name=$(jd_select 'storage account' --storage-account "$source" "$names") || return
    fi
    endpoint=$(LC_ALL=C awk -F '\t' -v name="$name" 'tolower($1) == tolower(name) { print $2; exit }' <<< "$rows")
    endpoint="${endpoint%/}"
    [[ "$endpoint" =~ ^https://[A-Za-z0-9.-]+$ ]] || { jd_fail "Storage account $name returned no valid Blob endpoint."; return 1; }
    JD_BLOB_ENDPOINT="$endpoint"
    jd_message INFO "Storage account: $name ($source)"
    containers=$(jd_tool az storage container-rm list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" \
        --storage-account "$name" --query '[].name' --output tsv) || return
    containers=$(jd_clean <<< "$containers")
    used=$( { jd_referenced container "$containers" "$JD_REFERENCE_VALUES"; jd_source_names "$containers"; } | jd_clean | LC_ALL=C sort -fu)
    if [[ -n "${JD_OPT_BLOB_CONTAINER:-}" ]]; then
        jd_contains_line "$JD_OPT_BLOB_CONTAINER" "$containers" || { jd_fail "Blob container $JD_OPT_BLOB_CONTAINER was not found in $name."; return 1; }
        JD_BLOB_CONTAINER="$JD_OPT_BLOB_CONTAINER"
        source=--blob-container
    else
        while IFS= read -r container; do
            [[ -n "$container" ]] || continue
            jd_contains_line "$container" "$used" || unused="$unused$container"$'\n'
        done <<< "$containers"
        unused=$(jd_clean <<< "$unused")
        if [[ -z "$unused" && "$(jd_count "$containers")" == 1 ]]; then
            JD_BLOB_CONTAINER="$containers"
            source='only container in the account'
        else
            JD_BLOB_CONTAINER=$(jd_select 'test Blob container' --blob-container 'containers not referenced by the application' "$unused") || return
            source='container not referenced by the application'
        fi
    fi
    if jd_contains_line "$JD_BLOB_CONTAINER" "$used"; then
        jd_message WARN "Blob tests will share the application container $JD_BLOB_CONTAINER. Use unique blob names and clean up test data separately."
    fi
    jd_message INFO "Blob container: $JD_BLOB_CONTAINER ($source)"
}

jd_sql_part() {
    # Text keeps strings for placeholder and variable checks; code also blanks strings.
    LC_ALL=C awk -v part="$1" '
    BEGIN { state = 0; depth = 0; quote = sprintf("%c", 39) }
    {
        line = $0; n = length(line); i = 1; text = ""; code = ""
        while (i <= n) {
            ch = substr(line, i, 1); pair = substr(line, i, 2)
            if (state == 0) {
                if (pair == "--") break
                if (pair == "/*") { state = 2; depth = 1; text = text " "; code = code " "; i += 2; continue }
                if (ch == quote) { state = 3; text = text ch; code = code " "; i++; continue }
                text = text ch; code = code ch; i++
            } else if (state == 2) {
                if (pair == "/*") { depth++; i += 2; continue }
                if (pair == "*/") { depth--; i += 2; if (depth == 0) state = 0; continue }
                i++
            } else {
                if (pair == quote quote) { text = text pair; i += 2; continue }
                if (ch == quote) { state = 0; text = text ch; code = code " "; i++; continue }
                text = text ch; i++
            }
        }
        if (part == "text") print text; else print code
    }' "$2"
}

jd_sql_match() { LC_ALL=C grep -Eiq -- "$2" <<< "$1"; }

jd_sql_problems() {
    local text code joined_text joined_code placeholder stripped
    text=$(jd_sql_part text "$1") || return
    code=$(jd_sql_part code "$1") || return
    joined_text=$(tr '\n' ' ' <<< "$text")
    joined_code=$(tr '\n' ' ' <<< "$code")
    placeholder=$(LC_ALL=C grep -Eo '<([A-Z]|[a-z][A-Za-z0-9_.-]*[A-Z_-])[A-Za-z0-9_.-]*>' <<< "$joined_text" | head -n 1) || true
    if [[ -n "$placeholder" ]]; then printf 'placeholder %s\n' "$placeholder"; fi
    if jd_sql_match "$joined_code" '(^|[^[:alnum:]_])(create|alter|drop)[[:space:]]+(user|role|login|group)([^[:alnum:]_]|$)'; then
        printf '%s\n' 'user or role management'
    fi
    if jd_sql_match "$joined_code" '(^|[^[:alnum:]_])(grant|revoke|deny)([^[:alnum:]_]|$)'; then printf '%s\n' 'permission statement'; fi
    if jd_sql_match "$joined_code" '(^|[^[:alnum:]_])(drop[[:space:]]+(database|schema|table|view|owned)|truncate|(create|alter)[[:space:]]+database)([^[:alnum:]_]|$)'; then
        printf '%s\n' 'destructive or database-level statement'
    fi
    if jd_sql_match "$joined_code" '(^|[^[:alnum:]_])pgaadauth_'; then printf '%s\n' 'Microsoft Entra principal management'; fi
    if jd_sql_match "$joined_code" '(^|[^[:alnum:]_])create[[:space:]]+schema([^[:alnum:]_]|$)'; then printf '%s\n' 'schema creation; use the public schema'; fi
    # psql expands :'name' (split as a string here), :"name" and :name, but not text inside string literals.
    if jd_sql_match "$joined_text" "(^|[^:[:alnum:]_]):'[A-Za-z_][A-Za-z0-9_]*'" ||
        jd_sql_match "$joined_code" "(^|[^:[:alnum:]_]):(\"[A-Za-z_][A-Za-z0-9_]*\"|[A-Za-z_])"; then
        printf '%s\n' 'psql variable'
    fi
    stripped=$(sed -E -e 's/^[[:space:]]*\\set[[:space:]]+ON_ERROR_STOP([[:space:]].*)?$//' -e 's/\\q?echo([[:space:]].*)?$//' <<< "$code")
    if LC_ALL=C grep -Eq '\\[A-Za-z!?]' <<< "$stripped"; then printf '%s\n' 'psql meta-command'; fi
    return 0
}

jd_resolve_app_sql() {
    local path problems candidates valid='' count source
    local guidance='The workshop scripts create DB users and grant permissions; keep only tables, indexes and seed data. No SQL was run.'
    JD_APP_SQL=()
    if (( ${#JD_SQL_PATHS[@]} > 0 )); then
        for path in "${JD_SQL_PATHS[@]}"; do
            [[ -f "$path" && -r "$path" ]] || { jd_fail "SQL file not found or unreadable: $path"; return 1; }
            problems=$(jd_sql_problems "$path") || return
            if [[ -n "$problems" ]]; then
                jd_fail "Review $path in workshop step 5 ($(jd_join "$problems")). $guidance"
                return 1
            fi
            JD_APP_SQL+=("$path")
        done
        source=--sql-path
    else
        [[ -d infra ]] || { jd_fail 'No SQL files were found under infra/. Specify the reviewed schema SQL with --sql-path.'; return 1; }
        candidates=$(find infra -type f -name '*.sql' | LC_ALL=C sort)
        [[ -n "$candidates" ]] || { jd_fail 'No SQL files were found under infra/. Specify the reviewed schema SQL with --sql-path.'; return 1; }
        while IFS= read -r path; do
            [[ -n "$path" ]] || continue
            problems=$(jd_sql_problems "$path") || return
            if [[ -n "$problems" ]]; then jd_message WARN "Skipped SQL $path: $(jd_join "$problems")"
            else valid="$valid$path"$'\n'; fi
        done <<< "$candidates"
        valid=$(jd_clean <<< "$valid")
        count=$(jd_count "$valid")
        if [[ "$count" == 0 ]]; then
            jd_fail "No SQL file under infra/ contains only tables, indexes and seed data. Review the SQL in workshop step 5. $guidance"
            return 1
        fi
        if [[ "$count" != 1 ]]; then
            if LC_ALL=C awk -F/ '$NF !~ /^[0-9]/ { found = 1 } END { exit found ? 0 : 1 }' <<< "$valid"; then
                jd_fail "Multiple SQL files were found: $(jd_join "$valid"). Specify the execution order with --sql-path."
                return 1
            fi
            valid=$(LC_ALL=C awk -F/ '{ print $NF "\t" $0 }' <<< "$valid" | LC_ALL=C sort | cut -f2-)
            source='numbered SQL files under infra/'
        else
            source='only runnable SQL file under infra/'
        fi
        while IFS= read -r path; do JD_APP_SQL+=("$path"); done <<< "$valid"
    fi
    jd_message INFO "Schema SQL: $(jd_join "$(printf '%s\n' "${JD_APP_SQL[@]}")") ($source)"
}

jd_certificate() (
    set -e
    local directory complete=false
    jd_require curl
    jd_require openssl
    directory=$(mktemp -d)
    trap 'if [[ "$complete" != true ]]; then rm -f -- "$directory/digicert.der" "$directory/microsoft.der" "$directory/digicert.pem" "$directory/microsoft.pem" "$directory/roots.pem"; rmdir -- "$directory"; fi' EXIT
    jd_message INFO 'Downloading Azure PostgreSQL root CAs from DigiCert and Microsoft.'
    jd_tool curl --fail --silent --show-error --location --max-time 30 --output "$directory/digicert.der" 'https://cacerts.digicert.com/DigiCertGlobalRootG2.crt'
    jd_tool curl --fail --silent --show-error --location --max-time 30 --output "$directory/microsoft.der" 'https://www.microsoft.com/pkiops/certs/Microsoft%20RSA%20Root%20Certificate%20Authority%202017.crt'
    jd_tool openssl x509 -inform DER -in "$directory/digicert.der" -out "$directory/digicert.pem"
    jd_tool openssl x509 -inform DER -in "$directory/microsoft.der" -out "$directory/microsoft.pem"
    cat "$directory/digicert.pem" "$directory/microsoft.pem" > "$directory/roots.pem"
    [[ -s "$directory/roots.pem" ]] || { jd_fail 'The CA bundle is empty.'; exit 1; }
    rm -- "$directory/digicert.der" "$directory/microsoft.der" "$directory/digicert.pem" "$directory/microsoft.pem"
    complete=true
    printf '%s\n' "$directory/roots.pem"
)

jd_firewall() {
    local ip="$1" name existing
    jd_ipv4 "$ip" || { jd_fail 'Supply one unambiguous IPv4 address, not an all-Azure or all-internet address.'; return 1; }
    jd_context || return
    jd_resolve_server || return
    name="allow-local-${ip//./-}"
    existing=$(jd_tool az postgres flexible-server firewall-rule list --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --server-name "$JD_SERVER" --query "[?name=='$name'].[startIpAddress,endIpAddress]" --output tsv) || return
    if [[ -n "$existing" ]]; then
        [[ "$existing" == "$ip"$'\t'"$ip" ]] || { jd_fail "Rule $name exists with a different range; it will not be overwritten."; return 1; }
        jd_message PASS "The individual client IP is already allowed: $ip"
        return
    fi
    jd_confirm "Add $name on PostgreSQL $JD_SERVER for $ip only? Existing rules will be preserved." || return
    jd_tool az postgres flexible-server firewall-rule create --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --server-name "$JD_SERVER" --name "$name" --start-ip-address "$ip" --end-ip-address "$ip" --output none || return
    jd_message PASS "Registered client IP: $ip"
}

jd_sql() (
    set -e
    local phase="$1" database description verify_schema=false script_directory file
    local -a files arguments
    [[ -f azure.yaml ]] || { jd_fail 'Run this helper from the application root containing azure.yaml.'; exit 1; }
    if [[ "$phase" == schema ]]; then jd_resolve_app_sql; fi
    [[ -n "${PGSSLROOTCERT:-}" && -s "$PGSSLROOTCERT" ]] || { jd_fail 'Set PGSSLROOTCERT to the prepared CA bundle first.'; exit 1; }
    jd_require psql
    jd_context
    jd_db_info
    script_directory="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
    if [[ "$phase" == users ]]; then
        database=postgres
        files=("$script_directory/java-db-users.sql")
        description='create the web/worker principals if missing and grant CONNECT and schema USAGE'
    else
        database="$JD_DATABASE"
        verify_schema=true
        files=("${JD_APP_SQL[@]}" "$script_directory/java-db-grants.sql")
        description="run $(jd_join "$(printf '%s\n' "${JD_APP_SQL[@]}")") and grant the web/worker table permissions"
    fi
    files+=("$script_directory/java-db-permissions.sql")
    jd_confirm "Connect to $JD_HOST / $database as $JD_ADMIN and $description? This changes DB objects and permissions; it is not automatically undone or retried."
    trap 'unset PGPASSWORD' EXIT
    PGPASSWORD=$(jd_tool az account get-access-token --subscription "$JD_SUBSCRIPTION" --resource-type oss-rdbms --query accessToken --output tsv)
    [[ -n "$PGPASSWORD" && "$PGPASSWORD" != *[[:space:]]* ]] || { jd_fail 'Token acquisition did not return one token.'; exit 1; }
    export PGPASSWORD PGSSLMODE=verify-full
    arguments=(--no-psqlrc --no-password --pset pager=off --host "$JD_HOST" --dbname "$database" --username "$JD_ADMIN" --set ON_ERROR_STOP=on
        --set "web_identity_name=$JD_WEB_IDENTITY" --set "worker_identity_name=$JD_WORKER_IDENTITY"
        --set "web_identity_object_id=$JD_WEB_PRINCIPAL" --set "worker_identity_object_id=$JD_WORKER_PRINCIPAL"
        --set "database_name=$JD_DATABASE" --set "verify_schema=$verify_schema")
    for file in "${files[@]}"; do arguments+=(--file "$file"); done
    if ! jd_tool psql "${arguments[@]}"; then
        jd_fail 'SQL or permission verification failed; changes may be partially applied. Inspect the database before retrying.'
        exit 1
    fi
    jd_message PASS 'SQL and effective permission checks completed. Review the printed roles and grants for unexpected inheritance.'
)

jd_status() {
    local app role row state latest ready external port fqdn revision active health running result code final final_host failed=0 web_url='' web_host=''
    jd_context || return
    jd_require curl || return
    jd_load_apps || return
    for role in web worker; do
        app=$(jd_resolve_app "$role") || return
        row=$(jd_tool az containerapp show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" \
            --query '[[properties.provisioningState,properties.latestRevisionName,properties.latestReadyRevisionName,properties.configuration.ingress.external,properties.configuration.ingress.targetPort,properties.configuration.ingress.fqdn]]' --output tsv) || return
        IFS=$'\t' read -r state latest ready external port fqdn <<< "$row"
        [[ -n "$latest" && "$latest" != None ]] || { jd_fail "$app has no latest revision."; return 1; }
        revision=$(jd_tool az containerapp revision show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" --revision "$latest" \
            --query '[[properties.active,properties.healthState,properties.runningState]]' --output tsv) || return
        IFS=$'\t' read -r active health running <<< "$revision"
        jd_message INFO "$app: provisioning=$state latest=$latest ready=$ready active=$active health=$health running=$running"
        if [[ "$state" != Succeeded || "$latest" != "$ready" || "$health" != Healthy || ! "$active" =~ ^([Tt]rue)$ ]]; then failed=1; fi
        case "$running" in
            Running|RunningAtMaxScale) ;;
            ScaledToZero|ScaleToZero) [[ "$role" == web ]] || failed=1 ;;
            *) failed=1 ;;
        esac
        if [[ "$role" == web ]]; then
            if [[ ! "$external" =~ ^([Tt]rue)$ || ! "$port" =~ ^[1-9][0-9]*$ || ! "$fqdn" =~ ^[A-Za-z0-9.-]+$ ]]; then
                jd_message FAIL "$app must have external ingress with a target port and FQDN."
                failed=1
            else
                jd_message INFO "$app ingress: external, target port $port"
                web_url="https://$fqdn"
                web_host="$fqdn"
            fi
        elif [[ "$external" != None || "$port" != None || "$fqdn" != None ]]; then
            jd_message FAIL "$app ingress must be disabled."
            failed=1
        fi
        jd_tool az containerapp logs show --subscription "$JD_SUBSCRIPTION" --resource-group "$JD_GROUP" --name "$app" --type system --tail 20 || return
    done
    if [[ -n "$web_url" ]]; then
        jd_message INFO "Checking web HTTP availability: $web_url"
        # Follow redirects such as / to /storage, but only accept a final response from the same host.
        # Retry timeouts and temporary HTTP errors because a web app scaled to zero can take longer than one request to start.
        result=$(jd_tool curl --fail --silent --show-error --location --max-redirs 5 --max-time 30 --retry 5 --retry-delay 10 --output /dev/null \
            --write-out '%{http_code} %{url_effective}' "$web_url") || failed=1
        code="${result%% *}"
        final="${result#* }"
        final_host=$(sed -e 's#^[A-Za-z][A-Za-z0-9+.-]*://##' -e 's#[:/?].*$##' <<< "$final")
        [[ "$code" =~ ^2[0-9][0-9]$ ]] || { jd_message FAIL "Web returned HTTP ${code:-no response}."; failed=1; }
        if [[ -n "$final_host" && "$(jd_lower "$final_host")" != "$(jd_lower "$web_host")" ]]; then
            jd_message FAIL "Web redirected to another host: $final_host"
            failed=1
        fi
    fi
    jd_message MANUAL 'Upload, DB permissions, private Blob access, Service Bus and worker processing require separate approved integration/E2E tests.'
    [[ "$failed" == 0 ]] || { jd_fail 'Deployment readiness or HTTP availability checks failed.'; return 1; }
    jd_message PASS 'Latest revisions, ingress and HTTP availability checks passed; end-to-end functionality is not verified.'
}

jd_it_targets() {
    local key variable
    local -a keys
    jd_context || return
    jd_resolve_server || return
    jd_resolve_database || return
    jd_resolve_blob || return
    jd_resolve_servicebus || return
    keys=(AZURE_IT_PG_HOST:JD_HOST AZURE_IT_PG_DATABASE:JD_DATABASE AZURE_IT_BLOB_ENDPOINT:JD_BLOB_ENDPOINT
        AZURE_IT_BLOB_CONTAINER:JD_BLOB_CONTAINER AZURE_IT_SERVICEBUS_NAMESPACE:JD_SERVICEBUS_FQDN
        AZURE_IT_SERVICEBUS_QUEUE:JD_TEST_QUEUE AZURE_IT_APP_SERVICEBUS_NAMESPACE:JD_SERVICEBUS_FQDN
        AZURE_IT_APP_SERVICEBUS_QUEUE:JD_APP_QUEUE)
    # Integration test scripts read the resource group from azd, so store the discovered one when azd lacks it.
    if [[ -z "$JD_AZD_GROUP" ]]; then
        keys=(AZURE_RESOURCE_GROUP:JD_GROUP "${keys[@]}")
    elif [[ "$JD_AZD_GROUP" != "$JD_GROUP" ]]; then
        jd_message WARN "The azd environment keeps AZURE_RESOURCE_GROUP=$JD_AZD_GROUP, but these targets come from $JD_GROUP."
    fi
    printf '%s\n' 'Integration test targets to save in the azd environment:'
    for key in "${keys[@]}"; do
        variable="${key#*:}"
        printf '  %s=%s\n' "${key%%:*}" "${!variable}"
    done
    jd_confirm 'Save these values to the current azd environment with azd env set? Existing values with the same names are replaced.' || return
    for key in "${keys[@]}"; do
        variable="${key#*:}"
        jd_tool azd env set "${key%%:*}" "${!variable}" >/dev/null || return
    done
    jd_message PASS 'Saved the integration test targets. Review data access, network and cost before running the tests.'
}

jd_options() {
    case "$1" in
        certificate) printf '%s' '' ;;
        firewall) printf '%s' '--client-ip --resource-group --server' ;;
        info|users) printf '%s' '--resource-group --web-app --worker-app --server --database' ;;
        schema) printf '%s' '--resource-group --web-app --worker-app --server --database --sql-path' ;;
        status) printf '%s' '--resource-group --web-app --worker-app' ;;
        it-targets) printf '%s' '--resource-group --server --database --storage-account --blob-container --servicebus-namespace --app-queue --test-queue' ;;
        *) return 1 ;;
    esac
}

jd_main() (
    set -eo pipefail
    local action="$1" allowed option value
    shift
    allowed=$(jd_options "$action") || { jd_fail 'Unknown deployment action.'; exit 2; }
    if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
        printf '%s\n' "Run from the application root. Action: $action. Values are discovered from azd and Azure resources. Options: ${allowed:-none}. Repeat --sql-path to set the execution order. Mutating actions require interactive approval."
        exit 0
    fi
    JD_SQL_PATHS=()
    while [[ $# -gt 0 ]]; do
        option="$1"
        case " $allowed " in
            *" $option "*) ;;
            *) jd_fail "Unknown argument: $option. Options: ${allowed:-none}"; exit 2 ;;
        esac
        [[ $# -ge 2 && -n "$2" ]] || { jd_fail "Missing value for $option"; exit 2; }
        value="$2"
        shift 2
        case "$option" in
            --client-ip) JD_OPT_CLIENT_IP="$value" ;;
            --resource-group) JD_OPT_RESOURCE_GROUP="$value" ;;
            --web-app) JD_OPT_WEB_APP="$value" ;;
            --worker-app) JD_OPT_WORKER_APP="$value" ;;
            --server) JD_OPT_SERVER="$value" ;;
            --database) JD_OPT_DATABASE="$value" ;;
            --sql-path) JD_SQL_PATHS+=("$value") ;;
            --storage-account) JD_OPT_STORAGE_ACCOUNT="$value" ;;
            --blob-container) JD_OPT_BLOB_CONTAINER="$value" ;;
            --servicebus-namespace) JD_OPT_SERVICEBUS_NAMESPACE="$value" ;;
            --app-queue) JD_OPT_APP_QUEUE="$value" ;;
            --test-queue) JD_OPT_TEST_QUEUE="$value" ;;
        esac
    done
    case "$action" in
        firewall) [[ -n "${JD_OPT_CLIENT_IP:-}" ]] || { jd_fail 'Usage: --client-ip IPv4'; exit 2; }; jd_firewall "$JD_OPT_CLIENT_IP" ;;
        certificate) jd_certificate ;;
        info) jd_context; jd_db_info ;;
        users|schema) jd_sql "$action" ;;
        status) jd_status ;;
        it-targets) jd_it_targets ;;
    esac
)
