{{/* Expand the name of the chart. */}}
{{- define "fivem-server.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Fullname: prefer the release name (one release == one game server), so the
release name you choose (e.g. "test-01") becomes the resource name prefix.
*/}}
{{- define "fivem-server.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}

{{- define "fivem-server.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "fivem-server.labels" -}}
helm.sh/chart: {{ include "fivem-server.chart" . }}
{{ include "fivem-server.selectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
app.kubernetes.io/part-of: fivem-fleet
{{- end -}}

{{- define "fivem-server.selectorLabels" -}}
app.kubernetes.io/name: {{ include "fivem-server.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{/* Name of the Secret holding the license key + db password. */}}
{{- define "fivem-server.secretName" -}}
{{- printf "%s-secrets" (include "fivem-server.fullname" .) -}}
{{- end -}}
