{{/*
Expand the name of the chart.
*/}}
{{- define "nofire-edge.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "nofire-edge.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "nofire-edge.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "nofire-edge.labels" -}}
helm.sh/chart: {{ include "nofire-edge.chart" . }}
{{ include "nofire-edge.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "nofire-edge.selectorLabels" -}}
app.kubernetes.io/name: {{ include "nofire-edge.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "nofire-edge.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "nofire-edge.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Create the image string
*/}}
{{- define "nofire-edge.image" -}}
{{- printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion) }}
{{- end }}

{{/*
Create config name
*/}}
{{- define "nofire-edge.configName" -}}
{{- printf "%s-config" (include "nofire-edge.fullname" .) }}
{{- end }}

{{/*
Create ServiceMonitor namespace
*/}}
{{- define "nofire-edge.serviceMonitorNamespace" -}}
{{- if .Values.monitoring.serviceMonitor.namespace }}
{{- .Values.monitoring.serviceMonitor.namespace }}
{{- else }}
{{- .Release.Namespace }}
{{- end }}
{{- end }}

{{/*
Edge Proxy: fully qualified app name
*/}}
{{- define "nofire-edge.edgeProxy.fullname" -}}
{{- printf "%s-edge-proxy" (include "nofire-edge.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Edge Proxy: common labels
*/}}
{{- define "nofire-edge.edgeProxy.labels" -}}
helm.sh/chart: {{ include "nofire-edge.chart" . }}
{{ include "nofire-edge.edgeProxy.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Edge Proxy: selector labels
*/}}
{{- define "nofire-edge.edgeProxy.selectorLabels" -}}
app.kubernetes.io/name: {{ include "nofire-edge.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: edge-proxy
{{- end }}

{{/*
Edge Proxy: image string
*/}}
{{- define "nofire-edge.edgeProxy.image" -}}
{{- $repo := .Values.edgeProxy.image.repository | default "edge-proxy" -}}
{{- printf "%s:%s" $repo (include "nofire-edge.edgeProxy.imageTag" .) }}
{{- end }}

{{/*
Edge Proxy: effective image tag (edgeProxy.image.tag, then image.tag, then
the chart appVersion)
*/}}
{{- define "nofire-edge.edgeProxy.imageTag" -}}
{{- .Values.edgeProxy.image.tag | default .Values.image.tag | default .Chart.AppVersion | toString -}}
{{- end }}

{{- /*
nofire-edge.edgeProxy.versionGuard fails the render when the edge-proxy image
is older than Edge v3.14.0 but the values ask for what only v3.14.0 has: the
/readyz readiness path or stream protocol 3. Such a pod would never turn
Ready, so the rollout would stall. A leftover image.tag pin from chart 0.13.0
(for example via --reset-then-reuse-values) is the usual cause. It also fails
for protocol 2 with an image older than v3.11.0: that agent ignores the
connector key NOFire sends. Tags that are
not semver (digests, "latest", branch builds) are not checked. Pre-releases of
v3.14.0 (v3.14.0-rc1) count as v3.14.0: "<3.14.0-0" is below every 3.14.0
pre-release. Writes nothing.
*/ -}}
{{- define "nofire-edge.edgeProxy.versionGuard" -}}
{{- $tag := include "nofire-edge.edgeProxy.imageTag" . -}}
{{- $semver := `^v?(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$` -}}
{{- if regexMatch $semver $tag -}}
{{- if semverCompare "<3.14.0-0" (trimPrefix "v" $tag) -}}
{{- $probe := .Values.edgeProxy.readinessProbe | default dict -}}
{{- $path := "" -}}
{{- if kindIs "map" $probe -}}
{{- $httpGet := get $probe "httpGet" -}}
{{- if kindIs "map" $httpGet -}}{{- $path = get $httpGet "path" | toString -}}{{- end -}}
{{- end -}}
{{- $stream := .Values.edgeProxy.stream | default dict -}}
{{- $proto := 0 -}}
{{- if kindIs "map" $stream -}}
{{- $pv := toString (get $stream "protocolVersion") -}}
{{- if regexMatch "^[0-9]+$" $pv -}}{{- $proto = atoi $pv -}}{{- end -}}
{{- end -}}
{{- /* Edge v3.11.0 is the first to route by connector key, which protocol 2 announces. */ -}}
{{- $oldProto := ternary 1 2 (semverCompare "<3.11.0-0" (trimPrefix "v" $tag)) -}}
{{- $bad := list -}}
{{- if eq $path "/readyz" -}}{{- $bad = append $bad "edgeProxy.readinessProbe.httpGet.path is /readyz" -}}{{- end -}}
{{- if ge $proto 3 -}}{{- $bad = append $bad (printf "edgeProxy.stream.protocolVersion is %d" $proto) -}}{{- end -}}
{{- if $bad -}}
{{- fail (printf "edge-proxy image tag %q is older than Edge v3.14.0, but %s. Edge v3.13.x and older have no /readyz endpoint and do not support stream protocol 3, so the pod would never become ready. This usually comes from an image.tag or edgeProxy.image.tag pinned for chart 0.13.0 (for example brought back by helm upgrade --reset-then-reuse-values). Either use Edge v3.14.0 or later (remove the pin or set the tag to v3.14.0), or keep the older image and set edgeProxy.readinessProbe.httpGet.path to /healthz and edgeProxy.stream.protocolVersion to %d." $tag (join " and " $bad) $oldProto) -}}
{{- else if gt $proto $oldProto -}}
{{- fail (printf "edge-proxy image tag %q is older than Edge v3.11.0, but edgeProxy.stream.protocolVersion is %d. Protocol 2 tells NOFire that the agent routes each request by its connector key, which Edge v3.10.x and older do not do, so with two connections of one type a request can reach the wrong backend. Either use Edge v3.11.0 or later, or keep the older image and set edgeProxy.stream.protocolVersion to 1." $tag $proto) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /*
nofire-edge.edgeProxy.terminationGracePeriodSeconds: the pod's grace period.
null or an unset key (helm upgrade --reuse-values from a release older than
0.14.0) renders 60; an explicit 0 is kept; an integer string such as "30" is
accepted. "" or anything that is not a non-negative integer fails the render:
Kubernetes would reject it, or silently fall back to 30s for an empty value.
*/ -}}
{{- define "nofire-edge.edgeProxy.terminationGracePeriodSeconds" -}}
{{- $g := .Values.edgeProxy.terminationGracePeriodSeconds -}}
{{- if kindIs "invalid" $g -}}60
{{- else if kindIs "float64" $g -}}
{{- /* A number from a values file is a float64; toString would print 1000000 as 1e+06. */ -}}
{{- if and (eq $g (floor $g)) (ge $g 0.0) -}}{{- int64 $g -}}
{{- else -}}{{- fail (printf "edgeProxy.terminationGracePeriodSeconds must be a non-negative integer number of seconds (got %v); remove it or set null for the default of 60" $g) -}}{{- end -}}
{{- else if and (not (kindIs "bool" $g)) (regexMatch "^[0-9]+$" (toString $g)) -}}{{- atoi (toString $g) -}}
{{- else -}}
{{- fail (printf "edgeProxy.terminationGracePeriodSeconds must be a non-negative integer number of seconds (got %q); remove it or set null for the default of 60" (toString $g)) -}}
{{- end -}}
{{- end -}}

{{/*
Edge Proxy: service account name
*/}}
{{- define "nofire-edge.edgeProxy.serviceAccountName" -}}
{{- include "nofire-edge.edgeProxy.fullname" . }}
{{- end }}

{{/*
Edge Proxy: configmap name
*/}}
{{- define "nofire-edge.edgeProxy.configName" -}}
{{- printf "%s-config" (include "nofire-edge.edgeProxy.fullname" .) }}
{{- end }}

{{- /*
nofire-edge.typedPick copies the keys named in .spec from .src into the dict
.out, coercing each to the type the Edge expects. Values given as strings (for
example via --set-string) would otherwise crash the Edge's JSON decoder.
A key is kept when present, even if falsy (false, 0, "", []); an explicit null
counts as unset. .spec maps key -> int | bool | string | nestring | strlist
(nestring: an empty string counts as unset). .path prefixes error messages.
Writes nothing itself: call it as `{{- $_ := include "nofire-edge.typedPick" (dict ...) }}`.
*/ -}}
{{- define "nofire-edge.typedPick" -}}
{{- $src := .src | default dict -}}
{{- $path := .path -}}
{{- range $k, $t := .spec -}}
{{- if and (hasKey $src $k) (not (kindIs "invalid" (index $src $k))) -}}
{{- $v := index $src $k -}}
{{- $p := printf "%s.%s" $path $k -}}
{{- if eq $t "int" -}}
{{- /* A number from a values file is a float64; toString would print 1048576 as 1.048576e+06. */ -}}
{{- if and (kindIs "float64" $v) (eq $v (floor $v)) -}}{{- $_ := set $.out $k (int64 $v) -}}
{{- else -}}
{{- if not (regexMatch "^-?[0-9]+$" (toString $v)) -}}{{- fail (printf "%s must be an integer (got %v)" $p $v) -}}{{- end -}}
{{- $_ := set $.out $k (int64 $v) -}}
{{- end -}}
{{- else if eq $t "bool" -}}
{{- if kindIs "bool" $v -}}{{- $_ := set $.out $k $v -}}
{{- else if has (toString $v) (list "true" "false") -}}{{- $_ := set $.out $k (eq (toString $v) "true") -}}
{{- else -}}{{- fail (printf "%s must be a boolean (got %v)" $p $v) -}}{{- end -}}
{{- else if or (eq $t "string") (eq $t "nestring") -}}
{{- if or (kindIs "map" $v) (kindIs "slice" $v) -}}{{- fail (printf "%s must be a string" $p) -}}{{- end -}}
{{- if or (eq $t "string") (ne (toString $v) "") -}}{{- $_ := set $.out $k (toString $v) -}}{{- end -}}
{{- else if eq $t "strlist" -}}
{{- if not (kindIs "slice" $v) -}}{{- fail (printf "%s must be a list" $p) -}}{{- end -}}
{{- range $e := $v -}}{{- if not (kindIs "string" $e) -}}{{- fail (printf "%s entry %v must be a string" $p $e) -}}{{- end -}}{{- end -}}
{{- $_ := set $.out $k $v -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- /* nofire-edge.servicesJson: the Edge "services" object, with only the keys the user set. */ -}}
{{- define "nofire-edge.servicesJson" -}}
{{- $s := .Values.config.services | default dict -}}
{{- if not (kindIs "map" $s) -}}{{- fail "config.services must be a map" -}}{{- end -}}
{{- $out := dict -}}
{{- $_ := include "nofire-edge.typedPick" (dict "src" $s "path" "config.services" "out" $out "spec" (dict "workers" "int" "address" "nestring" "maxConns" "int" "readTimeout" "string" "writeTimeout" "string")) -}}
{{- $objects := dict
    "tls" (dict "enabled" "bool" "certFile" "string" "keyFile" "string" "caFile" "string" "requireClientCert" "bool" "minVersion" "string" "cipherSuites" "strlist")
    "compression" (dict "enabled" "bool" "type" "string" "level" "int")
    "handshake" (dict "timeout" "string" "contentType" "string") -}}
{{- range $name, $spec := $objects -}}
{{- $v := get $s $name -}}
{{- if and (hasKey $s $name) (not (kindIs "invalid" $v)) (not (kindIs "map" $v)) -}}{{- fail (printf "config.services.%s must be a map" $name) -}}{{- end -}}
{{- if kindIs "map" $v -}}
{{- $o := dict -}}
{{- $_ := include "nofire-edge.typedPick" (dict "src" $v "path" (printf "config.services.%s" $name) "out" $o "spec" $spec) -}}
{{- if $o -}}{{- $_ := set $out $name $o -}}{{- end -}}
{{- end -}}
{{- end -}}
{{- $out | toJson -}}
{{- end -}}

{{- /*
nofire-edge.captureJson: the Edge configMapCapture / envCapture object for
.src (a values map; .path prefixes error messages). Starts from the Edge
defaults, so unset keys render as defaults. The Edge only logs and skips an
invalid redactKeyPatterns regex, which with clearText would send the value in
the clear, so unknown keys and bad regexes fail the render instead.
*/ -}}
{{- define "nofire-edge.captureJson" -}}
{{- $src := .src | default dict -}}
{{- $path := .path -}}
{{- if not (kindIs "map" $src) -}}{{- fail (printf "%s must be a map" $path) -}}{{- end -}}
{{- range $key, $_ := $src -}}
{{- if not (has $key (list "clearText" "captureCap" "redactKeyPatterns")) -}}
{{- fail (printf "%s has unknown key %q; supported keys are clearText, captureCap and redactKeyPatterns" $path $key) -}}
{{- end -}}
{{- end -}}
{{- $out := dict "clearText" false "captureCap" 4096 "redactKeyPatterns" list -}}
{{- $_ := include "nofire-edge.typedPick" (dict "src" $src "path" $path "out" $out "spec" (dict "clearText" "bool" "captureCap" "int" "redactKeyPatterns" "strlist")) -}}
{{- range $p := $out.redactKeyPatterns -}}
{{- /* regexMatch reports a pattern that does not compile as false, but "|^" matches "" otherwise. */ -}}
{{- if not (regexMatch (printf "(?:%s)|^" $p) "") -}}{{- fail (printf "%s.redactKeyPatterns entry %q is not a valid regex" $path $p) -}}{{- end -}}
{{- /* A pattern like "a)|(b" passes the check above; regexFind rejects it. */ -}}
{{- $_ := regexFind $p "" -}}
{{- end -}}
{{- $out | toJson -}}
{{- end -}}

{{/*
GODEBUG env entry for a Go container, or nothing. A missing godebug key (an
upgrade with --reuse-values from an older chart) gets the default; "" omits
it. Pass checkEnv true where .Values.env is rendered: a GODEBUG entry
there wins.
*/}}
{{- define "nofire-edge.godebugEnv" -}}
{{- $v := .root.Values -}}
{{- $godebug := ternary $v.godebug "multipathtcp=0" (hasKey $v "godebug") | default "" | toString -}}
{{- $userSet := false -}}
{{- if .checkEnv -}}
{{- range $v.env -}}{{- if eq (toString .name) "GODEBUG" -}}{{- $userSet = true -}}{{- end -}}{{- end -}}
{{- end -}}
{{- if and $godebug (not $userSet) -}}
- name: GODEBUG
  value: {{ $godebug | quote }}
{{- end -}}
{{- end -}}

{{- /*
nofire-edge.restartCommandJson: the Edge publisher.commandPoll.restart object
when config.publisher.commandPoll.restart.enabled is true, else "". It holds
all the checks for the restart command, so the ConfigMap and the Roles in
restart-rbac.yaml fail the render the same way. A missing commandPoll key
(an upgrade with --reuse-values from an older chart) counts as disabled.
*/ -}}
{{- define "nofire-edge.restartCommandJson" -}}
{{- $pub := .Values.config.publisher | default dict -}}
{{- $cp := index $pub "commandPoll" -}}
{{- if and (not (kindIs "invalid" $cp)) (not (kindIs "map" $cp)) -}}{{- fail "config.publisher.commandPoll must be a map" -}}{{- end -}}
{{- range $key, $_ := $cp -}}
{{- if ne $key "restart" -}}
{{- fail (printf "config.publisher.commandPoll has unknown key %q; the supported key is restart" $key) -}}
{{- end -}}
{{- end -}}
{{- $cp = $cp | default dict -}}
{{- $src := index $cp "restart" -}}
{{- if and (not (kindIs "invalid" $src)) (not (kindIs "map" $src)) -}}{{- fail "config.publisher.commandPoll.restart must be a map" -}}{{- end -}}
{{- range $key, $_ := $src -}}
{{- if not (has $key (list "enabled" "namespaces" "signingKeys")) -}}
{{- fail (printf "config.publisher.commandPoll.restart has unknown key %q; supported keys are enabled, namespaces and signingKeys" $key) -}}
{{- end -}}
{{- end -}}
{{- $out := dict "enabled" false "namespaces" list "signingKeys" list -}}
{{- $_ := include "nofire-edge.typedPick" (dict "src" $src "path" "config.publisher.commandPoll.restart" "out" $out "spec" (dict "enabled" "bool" "namespaces" "strlist" "signingKeys" "strlist")) -}}
{{- if $out.enabled -}}
{{- if not $out.namespaces -}}
{{- fail "config.publisher.commandPoll.restart.enabled is true but config.publisher.commandPoll.restart.namespaces is empty; list the namespaces whose Deployments the agent may restart" -}}
{{- end -}}
{{- if not $out.signingKeys -}}
{{- fail "config.publisher.commandPoll.restart.enabled is true but config.publisher.commandPoll.restart.signingKeys is empty; paste the public keys from the NOFire AI Control Room" -}}
{{- end -}}
{{- $seen := list -}}
{{- range $ns := $out.namespaces -}}
{{- if not (and (le (len $ns) 63) (regexMatch "^[a-z0-9]([-a-z0-9]*[a-z0-9])?$" $ns)) -}}
{{- fail (printf "config.publisher.commandPoll.restart.namespaces entry %q is not a valid namespace name (a lowercase DNS-1123 label of at most 63 characters, no wildcard)" $ns) -}}
{{- end -}}
{{- if has $ns $seen -}}
{{- fail (printf "config.publisher.commandPoll.restart.namespaces lists %q more than once" $ns) -}}
{{- end -}}
{{- $seen = append $seen $ns -}}
{{- end -}}
{{- range $key := $out.signingKeys -}}
{{- if not (and (eq (mod (len $key) 4) 0) (regexMatch "^[A-Za-z0-9+/]+={0,2}$" $key)) -}}
{{- fail (printf "config.publisher.commandPoll.restart.signingKeys entry %q is not standard base64" $key) -}}
{{- end -}}
{{- end -}}
{{- $out | toJson -}}
{{- end -}}
{{- end -}}
